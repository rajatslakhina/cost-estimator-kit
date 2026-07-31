/// Where the per-step output length comes from.
///
/// This is the seam the package is built around, because output length is the one input to a
/// forecast that genuinely cannot be derived from the plan. Input tokens are countable before the
/// call; output tokens are a property of an answer that does not exist yet. Everything else here is
/// arithmetic — this is the part that has to be *learned*, and how it is learned is a deployment
/// decision rather than a library constant.
public protocol OutputLengthPredictor: Sendable {
    /// The output tokens to assume for one step at `shape`, or `fallback` when nothing is known.
    func predictedOutputTokens(for shape: InputShape, fallback: Int) async -> Int

    /// Record what a real step actually produced.
    func observe(shape: InputShape, outputTokens: Int) async
}

/// Always take the caller's prior, and never learn from a run.
///
/// The right choice for a deterministic forecast — a CI budget check, a test, an approval screen
/// that must show the same number twice.
public struct FixedOutputPredictor: OutputLengthPredictor {
    public init() {}

    public func predictedOutputTokens(for shape: InputShape, fallback: Int) async -> Int {
        fallback
    }

    public func observe(shape: InputShape, outputTokens: Int) async {}
}

/// An exponential moving average of observed output length, per shape.
///
/// EMA rather than a plain mean because the thing being tracked moves: a prompt revision, a model
/// swap, or a change in the tool set shifts output length permanently, and a lifetime average
/// spends hundreds of samples catching up. `alphaPercent` is how much weight the newest observation
/// carries — 100 means "trust only the last run", 0 means "never update".
public actor EMAOutputLengthPredictor: OutputLengthPredictor {
    public let alphaPercent: Int
    private var history: [InputShape: Int] = [:]

    public init(alphaPercent: Int = 30) throws {
        guard (0...100).contains(alphaPercent) else {
            throw EstimatorError.percentOutOfRange(name: "alphaPercent", value: alphaPercent)
        }
        self.alphaPercent = alphaPercent
    }

    public func predictedOutputTokens(for shape: InputShape, fallback: Int) -> Int {
        history[shape] ?? fallback
    }

    public func observe(shape: InputShape, outputTokens: Int) {
        guard let current = history[shape] else {
            history[shape] = outputTokens
            return
        }
        history[shape] = (outputTokens * alphaPercent + current * (100 - alphaPercent)) / 100
    }

    /// What has been learned for `shape`, or `nil` if this shape has never been observed.
    public func learnedOutputTokens(for shape: InputShape) -> Int? { history[shape] }

    public var observedShapeCount: Int { history.count }
}
