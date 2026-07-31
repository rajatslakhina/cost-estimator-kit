/// A price, in the two units budgets are actually written in.
///
/// Money is an integer count of **microcents** (1e-8 of a dollar), not a `Double` of dollars. A
/// forecast exists to be compared against a cap, and floating point makes that comparison
/// approximate at exactly the moment it has to be exact.
///
/// The field names and units line up with `QuotaGovernorKit.Cost`, so a forecast can be handed
/// straight to a reservation:
///
/// ```swift
/// let forecast = try await estimator.forecast(plan)
/// let hold = try Cost(tokens: forecast.expected.tokens, microcents: forecast.expected.microcents)
/// ```
///
/// The two packages stay independent — this one predicts, that one enforces — and neither imports
/// the other.
public struct Cost: Sendable, Equatable, CustomStringConvertible {
    public let tokens: Int
    public let microcents: Int

    public static let zero = Cost(unchecked: 0, 0)

    public init(tokens: Int, microcents: Int) throws {
        guard tokens >= 0, microcents >= 0 else {
            throw EstimatorError.negativeCost(tokens: tokens, microcents: microcents)
        }
        self.init(unchecked: tokens, microcents)
    }

    init(unchecked tokens: Int, _ microcents: Int) {
        self.tokens = tokens
        self.microcents = microcents
    }

    public var description: String { "\(tokens) tokens / \(microcents) microcents" }

    /// The cost rendered as dollars, for display only.
    ///
    /// Nothing inside this package consumes this value; every decision is made on `microcents`.
    public var dollars: Double { Double(microcents) / 100_000_000 }

    public static func + (lhs: Cost, rhs: Cost) -> Cost {
        Cost(unchecked: lhs.tokens + rhs.tokens, lhs.microcents + rhs.microcents)
    }

    public static func += (lhs: inout Cost, rhs: Cost) {
        lhs = lhs + rhs
    }

    func scaled(byPercent percent: Int) -> Cost {
        Cost(unchecked: tokens * percent / 100, microcents * percent / 100)
    }
}
