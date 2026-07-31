/// The handle a forecast is reconciled against later.
///
/// A monotonically increasing integer issued by the estimator, not a UUID. The package has no
/// Foundation dependency and no clock, so two identical runs produce identical output — which is
/// what makes a forecast testable, diffable in CI, and safe to print in an approval screen.
public struct ForecastID: Hashable, Sendable, CustomStringConvertible {
    public let value: Int

    init(_ value: Int) {
        self.value = value
    }

    public var description: String { "forecast#\(value)" }
}
