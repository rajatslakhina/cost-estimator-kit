/// Input and output tokens, kept apart on purpose.
///
/// Output tokens are the expensive half — commonly several times the input rate — and they are also
/// the half nobody can predict, because generation length is a property of the answer rather than
/// the question. A single `total` hides both facts: it makes an estimate look more certain than it
/// is, and it prices a 90/10 split the same as a 10/90 one.
public struct TokenUsage: Sendable, Equatable, CustomStringConvertible {
    public let input: Int
    public let output: Int

    public static let zero = TokenUsage(unchecked: 0, 0)

    public init(input: Int, output: Int) throws {
        guard input >= 0, output >= 0 else {
            throw EstimatorError.negativeTokens(input: input, output: output)
        }
        self.init(unchecked: input, output)
    }

    init(unchecked input: Int, _ output: Int) {
        self.input = input
        self.output = output
    }

    public var total: Int { input + output }

    public var description: String { "\(input) in / \(output) out" }

    public static func + (lhs: TokenUsage, rhs: TokenUsage) -> TokenUsage {
        TokenUsage(unchecked: lhs.input + rhs.input, lhs.output + rhs.output)
    }

    public static func += (lhs: inout TokenUsage, rhs: TokenUsage) {
        lhs = lhs + rhs
    }

    /// Scale both axes by `percent`/100, truncating toward zero.
    ///
    /// Truncation is deliberate and stated rather than hidden: a forecast that rounds up on every
    /// one of forty steps is not more conservative, it is wrong in a direction nobody chose.
    func scaled(byPercent percent: Int) -> TokenUsage {
        TokenUsage(unchecked: input * percent / 100, output * percent / 100)
    }
}
