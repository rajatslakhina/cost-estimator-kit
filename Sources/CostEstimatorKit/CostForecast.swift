/// A priced plan: a band, a breakdown, and the assumptions that produced them.
///
/// `expected` is the number to reserve against. `low` and `high` are the number to *argue* about —
/// they carry the width of the doubt, which is the part a point estimate throws away.
///
/// `naiveTokens` is here to be compared against `tokens`. It is what the same plan costs under the
/// estimate everyone writes first — every step priced like the first one, transcript growth
/// ignored. The gap between the two is the entire reason this package exists, and printing it next
/// to the real figure is more persuasive than any amount of documentation.
public struct CostForecast: Sendable, Equatable {
    public let id: ForecastID
    public let shape: InputShape

    /// Tokens after retry overhead — the figure `expected` is priced from.
    public let tokens: TokenUsage

    public let expected: Cost
    public let low: Cost
    public let high: Cost

    public let steps: [StepForecast]

    /// The half-width of the band, as a percentage of `expected`.
    public let spreadPercent: Int

    /// How many reconciled runs backed `spreadPercent`. Zero means the band is still the prior.
    public let calibrationSamples: Int

    /// How many times compaction fired across the run.
    public let compactionCount: Int

    /// The same plan under a flat per-step model, for contrast. Never used in a decision.
    public let naiveTokens: TokenUsage

    /// Whether the band came from measurement rather than from the configured prior.
    public var isCalibrated: Bool { calibrationSamples > 0 }

    /// How much larger the accumulating-transcript forecast is than the flat one, in percent.
    ///
    /// 100 means they agree. 340 means the naive estimate is short by a factor of 3.4.
    public var naiveUnderstatementPercent: Int {
        guard naiveTokens.total > 0 else { return 100 }
        return tokens.total * 100 / naiveTokens.total
    }
}
