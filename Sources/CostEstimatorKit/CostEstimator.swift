/// Prices a plan before it runs, then learns from how wrong it was.
///
/// The loop is deliberately small: `forecast` a plan, run it, `reconcile` what it actually used.
/// Each reconciliation feeds two things — the output-length predictor, which sharpens the next
/// point estimate, and this actor's own residual record, which sets the width of the next band.
///
/// An actor because the record is shared mutable state that several concurrent runs write to, and
/// a forecast that read a half-updated average would be quietly non-deterministic. There is no
/// clock, no network, and no Foundation dependency: the same plans against the same history produce
/// the same numbers on every machine.
public actor CostEstimator {
    private let priceBook: PriceBook
    private let predictor: OutputLengthPredictor
    private let policy: ForecastPolicy

    private var nextIdentifier = 1
    private var outstanding: [ForecastID: Pending] = [:]
    private var settled: Set<ForecastID> = []
    private var calibrations: [InputShape: Calibration] = [:]

    private struct Pending {
        let plan: WorkloadPlan
        let forecast: CostForecast
    }

    public init(
        priceBook: PriceBook,
        predictor: OutputLengthPredictor = FixedOutputPredictor(),
        policy: ForecastPolicy = .default
    ) {
        self.priceBook = priceBook
        self.predictor = predictor
        self.policy = policy
    }

    /// Forecasts still waiting to be reconciled.
    public var outstandingCount: Int { outstanding.count }

    /// Forecasts that have been reconciled exactly once.
    public var settledCount: Int { settled.count }

    /// Price `plan` and issue a handle to settle it against later.
    public func forecast(_ plan: WorkloadPlan) async throws -> CostForecast {
        let price = try priceBook.price(for: plan.model)
        let shape = plan.shape
        let perStep = await predictor.predictedOutputTokens(
            for: shape,
            fallback: plan.expectedOutputTokensPerStep
        )

        let walk = ContextGrowth.walk(plan: plan, outputTokensPerStep: perStep)
        let retryMultiplier = 100 + plan.retryOverheadPercent
        let tokens = walk.tokens.scaled(byPercent: retryMultiplier)
        let expected = Self.charge(tokens, at: price, cacheHitPercent: plan.cacheHitPercent)

        var spread = policy.priorSpreadPercent
        var backingSamples = 0
        if let record = calibrations[shape], record.samples >= policy.minimumSamplesForSpread {
            let measured = record.snapshot(for: shape).meanAbsoluteErrorPercent
            spread = min(measured, policy.maximumSpreadPercent)
            backingSamples = record.samples
        }

        let naive = TokenUsage(
            unchecked: plan.openingContextTokens * plan.steps,
            perStep * plan.steps
        ).scaled(byPercent: retryMultiplier)

        let identifier = ForecastID(nextIdentifier)
        nextIdentifier += 1

        let forecast = CostForecast(
            id: identifier,
            shape: shape,
            tokens: tokens,
            expected: expected,
            low: expected.scaled(byPercent: max(0, 100 - spread)),
            high: expected.scaled(byPercent: 100 + spread),
            steps: walk.steps,
            spreadPercent: spread,
            calibrationSamples: backingSamples,
            compactionCount: walk.compactionCount,
            naiveTokens: naive
        )
        outstanding[identifier] = Pending(plan: plan, forecast: forecast)
        return forecast
    }

    /// Settle a forecast against what the run actually used.
    ///
    /// - Parameter steps: how many steps actually ran, which is rarely what was planned. Output is
    ///   divided by it before being handed to the predictor, so a run that stopped early teaches
    ///   per-step length rather than a total that happens to be small.
    @discardableResult
    public func reconcile(
        _ identifier: ForecastID,
        actual: TokenUsage,
        steps: Int
    ) async throws -> Reconciliation {
        guard !settled.contains(identifier) else {
            throw EstimatorError.alreadyReconciled(identifier)
        }
        guard let pending = outstanding[identifier] else {
            throw EstimatorError.unknownForecast(identifier)
        }
        guard steps > 0 else { throw EstimatorError.nonPositiveSteps(steps) }

        let price = try priceBook.price(for: pending.plan.model)
        let actualCost = Self.charge(
            actual,
            at: price,
            cacheHitPercent: pending.plan.cacheHitPercent
        )
        let forecast = pending.forecast

        let tokenError = Reconciliation.errorPercent(
            forecast: forecast.tokens.total,
            actual: actual.total
        )
        let costError = Reconciliation.errorPercent(
            forecast: forecast.expected.microcents,
            actual: actualCost.microcents
        )

        await predictor.observe(shape: forecast.shape, outputTokens: actual.output / steps)
        let updated = record(tokenError, for: forecast.shape)

        outstanding[identifier] = nil
        settled.insert(identifier)

        return Reconciliation(
            id: identifier,
            shape: forecast.shape,
            forecastTokens: forecast.tokens,
            actualTokens: actual,
            forecastCost: forecast.expected,
            actualCost: actualCost,
            tokenErrorPercent: tokenError,
            costErrorPercent: costError,
            verdict: Self.verdict(forTokenError: tokenError, tolerance: policy.tolerancePercent),
            calibration: updated.snapshot(for: forecast.shape)
        )
    }

    private static func verdict(forTokenError error: Int, tolerance: Int) -> ForecastVerdict {
        if abs(error) <= tolerance { return .within }
        return error > 0 ? .overrun : .overestimate
    }

    /// Fold one residual into the record for `shape` and return the record as it now stands.
    private func record(_ errorPercent: Int, for shape: InputShape) -> Calibration {
        let updated: Calibration
        if var existing = calibrations[shape] {
            existing.record(errorPercent: errorPercent)
            updated = existing
        } else {
            updated = Calibration(firstErrorPercent: errorPercent)
        }
        calibrations[shape] = updated
        return updated
    }

    /// What the record says about `shape`, including shapes never seen.
    public func calibration(for shape: InputShape) -> CalibrationSnapshot {
        calibrations[shape]?.snapshot(for: shape) ?? .empty(for: shape)
    }

    /// Price a token count directly, for a caller that already knows its usage.
    public func charge(
        _ tokens: TokenUsage,
        model: ModelID,
        cacheHitPercent: Int = 0
    ) throws -> Cost {
        guard (0...100).contains(cacheHitPercent) else {
            throw EstimatorError.percentOutOfRange(name: "cacheHitPercent", value: cacheHitPercent)
        }
        return Self.charge(
            tokens,
            at: try priceBook.price(for: model),
            cacheHitPercent: cacheHitPercent
        )
    }

    private static func charge(
        _ tokens: TokenUsage,
        at price: ModelPrice,
        cacheHitPercent: Int
    ) -> Cost {
        let cached = tokens.input * cacheHitPercent / 100
        let fresh = tokens.input - cached
        let microcents = ModelPrice.charge(tokens: fresh, perMillion: price.inputPerMillion)
            + ModelPrice.charge(tokens: cached, perMillion: price.cachedInputPerMillion)
            + ModelPrice.charge(tokens: tokens.output, perMillion: price.outputPerMillion)
        return Cost(unchecked: tokens.total, microcents)
    }
}
