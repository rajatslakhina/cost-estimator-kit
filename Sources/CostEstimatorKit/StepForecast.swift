/// One step of the loop, priced on its own.
///
/// The per-step breakdown is not decoration. An agent loop's input cost is dominated by resending
/// the transcript, so the last step can cost many times the first — and a caller looking at a
/// single total has no way to see that, or to see which step compaction fired on.
public struct StepForecast: Sendable, Equatable {
    /// 1-based, matching how loops are described in a plan rather than how arrays are indexed.
    public let step: Int

    /// The whole transcript resent as input on this step.
    public let contextTokens: Int

    public let outputTokens: Int

    /// Whether the transcript was compacted on the way *into* this step. Never true for step 1.
    public let compactedBefore: Bool
}
