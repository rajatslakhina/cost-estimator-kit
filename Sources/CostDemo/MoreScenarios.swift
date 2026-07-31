import CostEstimatorKit

/// Retries are work that was planned for and then repeated.
func retrySection(_ estimator: CostEstimator) async throws -> Cost {
    rule("5. Retry overhead — work that runs more than once")
    var total = Cost.zero
    for overhead in [0, 25] {
        let plan = try WorkloadPlan(
            model: Catalogue.economy,
            taskKind: "classify",
            systemTokens: 600,
            promptTokens: 400,
            steps: 6,
            toolCallsPerStep: 1,
            toolResultTokens: 200,
            expectedOutputTokensPerStep: 120,
            retryOverheadPercent: overhead
        )
        let forecast = try await estimator.forecast(plan)
        print(pad("retry +\(overhead)%", 16) + pad("\(forecast.tokens)", 26) + usd(forecast.expected))
        total += forecast.expected
    }
    return total
}

/// The part that makes it an estimator rather than a spreadsheet.
func learningSection() async throws -> Cost {
    rule("6. Learning — five runs against a prior that is wrong")
    let predictor = try EMAOutputLengthPredictor(alphaPercent: 50)
    let estimator = CostEstimator(
        priceBook: try Catalogue.priceBook(),
        predictor: predictor,
        policy: .default
    )
    let plan = try WorkloadPlan(
        model: Catalogue.flagship,
        taskKind: "research",
        systemTokens: 3_000,
        promptTokens: 800,
        steps: 8,
        toolCallsPerStep: 1,
        toolResultTokens: 600,
        expectedOutputTokensPerStep: 200,   // the prior, and it is badly low
        cacheHitPercent: 80
    )
    // Reality is not one number. These are what the model actually writes, run to run.
    let truth = [700, 950, 600, 880, 640]

    print("prior 200 out/step · reality \(truth) out/step · alpha 50% · tolerance ±20%")
    print("")
    print(pad("run", 5) + pad("predicted", 26) + pad("actual", 26) + pad("err", 7)
        + pad("band", 8) + "verdict")
    var total = Cost.zero
    for run in 1...5 {
        let forecast = try await estimator.forecast(plan)
        let actual = try simulateRun(
            plan: plan,
            trueOutputPerStep: truth[run - 1],
            steps: plan.steps
        )
        let settled = try await estimator.reconcile(forecast.id, actual: actual, steps: plan.steps)
        print(pad("\(run)", 5)
            + pad("\(forecast.tokens)", 26)
            + pad("\(actual)", 26)
            + pad("\(settled.tokenErrorPercent)%", 7)
            + pad("±\(forecast.spreadPercent)%", 8)
            + "\(settled.verdict)")
        total += forecast.expected
    }
    let learned = await predictor.learnedOutputTokens(for: plan.shape) ?? 0
    let record = await estimator.calibration(for: plan.shape)
    print("")
    print("learned output/step   \(learned)  (started at the prior's 200)")
    print("calibration           \(record.samples) samples · MAPE \(record.meanAbsoluteErrorPercent)%"
        + " · bias \(record.meanSignedErrorPercent)%")
    print("settled / outstanding \(await estimator.settledCount) / \(await estimator.outstandingCount)")
    return total
}

/// The handoff this package was built for.
func handoffSection(_ estimator: CostEstimator) async throws -> Cost {
    rule("7. Handoff — the two integers QuotaGovernorKit reserves against")
    let plan = try WorkloadPlan(
        model: Catalogue.flagship,
        taskKind: "handoff",
        systemTokens: 2_000,
        promptTokens: 900,
        steps: 10,
        toolCallsPerStep: 2,
        toolResultTokens: 500,
        expectedOutputTokensPerStep: 400,
        retryOverheadPercent: 10,
        cacheHitPercent: 75
    )
    let forecast = try await estimator.forecast(plan)
    print("forecast   \(forecast.expected)")
    print("reserve    Cost(tokens: \(forecast.expected.tokens), "
        + "microcents: \(forecast.expected.microcents))")
    print("ceiling    Cost(tokens: \(forecast.high.tokens), "
        + "microcents: \(forecast.high.microcents))   ← the band's upper edge")
    print("no import either way — the units line up, the packages do not depend on each other")
    return forecast.expected
}

/// What it refuses, and why refusing beats guessing.
func refusalSection() async throws {
    rule("8. Refusals — a plan that cannot be priced is not priced")
    let estimator = CostEstimator(priceBook: try Catalogue.priceBook())
    await report("zero steps") {
        _ = try WorkloadPlan(
            model: Catalogue.economy, taskKind: "x", systemTokens: 10,
            promptTokens: 10, steps: 0, expectedOutputTokensPerStep: 10
        )
    }
    await report("compaction below its own floor") {
        _ = try WorkloadPlan(
            model: Catalogue.economy, taskKind: "x", systemTokens: 4_000,
            promptTokens: 1_000, steps: 4, expectedOutputTokensPerStep: 10,
            compaction: try CompactionPolicy(thresholdTokens: 4_500, retainedTokens: 0)
        )
    }
    await report("unpriced model") {
        _ = try await estimator.forecast(
            try WorkloadPlan(
                model: ModelID("never-priced"), taskKind: "x", systemTokens: 10,
                promptTokens: 10, steps: 1, expectedOutputTokensPerStep: 10
            )
        )
    }
    await report("settling the same forecast twice") {
        let plan = try WorkloadPlan(
            model: Catalogue.economy, taskKind: "x", systemTokens: 10,
            promptTokens: 10, steps: 1, expectedOutputTokensPerStep: 10
        )
        let forecast = try await estimator.forecast(plan)
        _ = try await estimator.reconcile(
            forecast.id, actual: try TokenUsage(input: 20, output: 10), steps: 1
        )
        _ = try await estimator.reconcile(
            forecast.id, actual: try TokenUsage(input: 20, output: 10), steps: 1
        )
    }
}

private func report(_ label: String, _ body: () async throws -> Void) async {
    do {
        try await body()
        print(pad(label, 34) + "accepted — unexpected")
    } catch let error as EstimatorError {
        print(pad(label, 34) + "refused: \(error)")
    } catch {
        print(pad(label, 34) + "refused: \(error)")
    }
}
