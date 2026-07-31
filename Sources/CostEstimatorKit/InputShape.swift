/// The key a prediction is remembered under.
///
/// Two runs of the same agent over a 4,000-token prompt and a 4,100-token prompt behave the same
/// way; a run over a 400,000-token prompt does not. Bucketing by binary magnitude gives history
/// somewhere useful to accumulate — exact token counts would make every run its own unique key and
/// the predictor would never learn anything.
///
/// `taskKind` separates behaviours that share a model. "summarise" and "refactor a repository" are
/// not the same distribution of output length, and averaging them produces a number that fits
/// neither.
public struct InputShape: Hashable, Sendable, CustomStringConvertible {
    public let model: ModelID
    public let taskKind: String
    public let sizeBucket: Int

    public init(model: ModelID, taskKind: String, inputTokens: Int) {
        self.model = model
        self.taskKind = taskKind
        self.sizeBucket = Self.bucket(for: inputTokens)
    }

    /// `floor(log2(tokens)) + 1`, computed on the integer rather than through `Double`.
    ///
    /// Bucket 0 is reserved for "no input at all", so an empty prompt never shares history with a
    /// one-token one.
    public static func bucket(for tokens: Int) -> Int {
        guard tokens > 0 else { return 0 }
        return Int.bitWidth - tokens.leadingZeroBitCount
    }

    public var description: String { "\(model)/\(taskKind)/b\(sizeBucket)" }
}
