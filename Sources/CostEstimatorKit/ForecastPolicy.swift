/// How much doubt to publish around a forecast, and when a forecast counts as having been right.
///
/// A single number is the wrong output for this problem. Output length is not deterministic, so an
/// honest forecast is a band, and the width of that band is the one thing a caller can act on: a
/// narrow band can back a hard cap, a wide one can only back an alert.
///
/// The band starts at `priorSpreadPercent` — an admitted guess — and is replaced by the measured
/// error once a shape has enough history to have earned it.
public struct ForecastPolicy: Sendable, Equatable {
    public let priorSpreadPercent: Int
    public let tolerancePercent: Int
    public let minimumSamplesForSpread: Int
    public let maximumSpreadPercent: Int

    /// A deliberately wide prior: ±40%, tolerant to ±20%, trusting measurement after 3 samples.
    ///
    /// Wide because the failure that costs money is a band too narrow to contain the truth, and the
    /// failure that costs nothing is a band that looks embarrassing until it tightens.
    public static let `default` = ForecastPolicy(
        unchecked: 40,
        tolerance: 20,
        minimumSamples: 3,
        maximum: 200
    )

    public init(
        priorSpreadPercent: Int,
        tolerancePercent: Int,
        minimumSamplesForSpread: Int,
        maximumSpreadPercent: Int
    ) throws {
        guard priorSpreadPercent >= 0 else {
            throw EstimatorError.percentOutOfRange(
                name: "priorSpreadPercent",
                value: priorSpreadPercent
            )
        }
        guard tolerancePercent >= 0 else {
            throw EstimatorError.percentOutOfRange(name: "tolerancePercent", value: tolerancePercent)
        }
        guard minimumSamplesForSpread >= 1 else {
            throw EstimatorError.negativeConfiguration(
                name: "minimumSamplesForSpread",
                value: minimumSamplesForSpread
            )
        }
        guard maximumSpreadPercent >= priorSpreadPercent else {
            throw EstimatorError.percentOutOfRange(
                name: "maximumSpreadPercent",
                value: maximumSpreadPercent
            )
        }
        self.priorSpreadPercent = priorSpreadPercent
        self.tolerancePercent = tolerancePercent
        self.minimumSamplesForSpread = minimumSamplesForSpread
        self.maximumSpreadPercent = maximumSpreadPercent
    }

    init(unchecked prior: Int, tolerance: Int, minimumSamples: Int, maximum: Int) {
        self.priorSpreadPercent = prior
        self.tolerancePercent = tolerance
        self.minimumSamplesForSpread = minimumSamples
        self.maximumSpreadPercent = maximum
    }
}
