/// Whether a forecast survived contact with the run it priced.
public enum ForecastVerdict: Sendable, Equatable, CustomStringConvertible {
    /// Within tolerance. The forecast was usable.
    case within
    /// The run cost materially more than forecast — the expensive direction.
    case overrun
    /// The run cost materially less than forecast — headroom held and never spent.
    case overestimate

    public var description: String {
        switch self {
        case .within: return "within"
        case .overrun: return "overrun"
        case .overestimate: return "overestimate"
        }
    }
}

/// The forecast, the outcome, and the distance between them.
///
/// Costs on both sides are priced from the same price book, so the error attributed here is error
/// in predicting *work*, not drift in what that work was billed at. A mid-run price change is a
/// real problem and a different one; folding it in here would make the estimator look wrong for
/// something it never claimed to predict.
public struct Reconciliation: Sendable, Equatable {
    public let id: ForecastID
    public let shape: InputShape
    public let forecastTokens: TokenUsage
    public let actualTokens: TokenUsage
    public let forecastCost: Cost
    public let actualCost: Cost

    /// Signed: positive means the run used more tokens than forecast.
    public let tokenErrorPercent: Int

    /// Signed: positive means the run cost more than forecast.
    public let costErrorPercent: Int

    public let verdict: ForecastVerdict

    /// The record for this shape, including the sample just added.
    public let calibration: CalibrationSnapshot

    /// `(actual - forecast) * 100 / forecast`, defined as 0 when the forecast was 0.
    ///
    /// A zero forecast has no percentage to be wrong by. Reporting a divide-by-zero as "infinitely
    /// wrong" would poison the running average that the next band is drawn from.
    static func errorPercent(forecast: Int, actual: Int) -> Int {
        guard forecast > 0 else { return 0 }
        return (actual - forecast) * 100 / forecast
    }
}
