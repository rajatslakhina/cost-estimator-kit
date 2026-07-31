/// What the record says about forecasts of this shape.
///
/// Two numbers, because they answer different questions. `meanAbsoluteErrorPercent` is how *wide*
/// the band should be — how wrong forecasts of this shape tend to be, in either direction.
/// `meanSignedErrorPercent` is whether they are wrong in a *consistent* direction: a persistent
/// +30% means the plans being submitted understate the work, which is a fact about the caller, not
/// about the estimator.
///
/// The estimator applies the first and only reports the second. Silently correcting a bias while
/// the output-length predictor is also learning from the same runs would leave two feedback loops
/// chasing each other, and a forecast nobody could explain.
public struct CalibrationSnapshot: Sendable, Equatable {
    public let shape: InputShape
    public let samples: Int
    public let meanAbsoluteErrorPercent: Int
    public let meanSignedErrorPercent: Int

    public var hasHistory: Bool { samples > 0 }

    static func empty(for shape: InputShape) -> CalibrationSnapshot {
        CalibrationSnapshot(
            shape: shape,
            samples: 0,
            meanAbsoluteErrorPercent: 0,
            meanSignedErrorPercent: 0
        )
    }
}

/// Running residuals for one shape.
///
/// Only ever created by recording a first observation, so `samples` is never zero and the averages
/// never divide by it.
struct Calibration {
    private(set) var samples: Int
    private var sumAbsolute: Int
    private var sumSigned: Int

    init(firstErrorPercent errorPercent: Int) {
        self.samples = 1
        self.sumAbsolute = abs(errorPercent)
        self.sumSigned = errorPercent
    }

    mutating func record(errorPercent: Int) {
        samples += 1
        sumAbsolute += abs(errorPercent)
        sumSigned += errorPercent
    }

    func snapshot(for shape: InputShape) -> CalibrationSnapshot {
        CalibrationSnapshot(
            shape: shape,
            samples: samples,
            meanAbsoluteErrorPercent: sumAbsolute / samples,
            meanSignedErrorPercent: sumSigned / samples
        )
    }
}
