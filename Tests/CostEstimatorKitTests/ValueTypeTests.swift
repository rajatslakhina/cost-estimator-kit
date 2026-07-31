import XCTest
@testable import CostEstimatorKit

final class ValueTypeTests: XCTestCase {
    func testModelIDWrapsAndPrintsItsRawValue() {
        let literal: ModelID = "gpt-shaped"
        XCTAssertEqual(literal, ModelID("gpt-shaped"))
        XCTAssertEqual(literal.rawValue, "gpt-shaped")
        XCTAssertEqual(literal.description, "gpt-shaped")
        XCTAssertNotEqual(literal, ModelID("other"))
    }

    func testTokenUsageAddsScalesAndRefusesNegatives() throws {
        let usage = try TokenUsage(input: 300, output: 120)
        XCTAssertEqual(usage.total, 420)
        XCTAssertEqual(usage.description, "300 in / 120 out")
        XCTAssertEqual(TokenUsage.zero.total, 0)

        var running = usage
        running += try TokenUsage(input: 100, output: 80)
        XCTAssertEqual(running, try TokenUsage(input: 400, output: 200))
        XCTAssertEqual(running.scaled(byPercent: 125), try TokenUsage(input: 500, output: 250))
        XCTAssertEqual(running.scaled(byPercent: 0), TokenUsage.zero)

        XCTAssertThrowsError(try TokenUsage(input: -1, output: 0)) { error in
            XCTAssertEqual(error as? EstimatorError, .negativeTokens(input: -1, output: 0))
        }
        XCTAssertThrowsError(try TokenUsage(input: 0, output: -5)) { error in
            XCTAssertEqual(error as? EstimatorError, .negativeTokens(input: 0, output: -5))
        }
    }

    func testCostAddsScalesConvertsAndRefusesNegatives() throws {
        let cost = try Cost(tokens: 1_000, microcents: 200_000_000)
        XCTAssertEqual(cost.description, "1000 tokens / 200000000 microcents")
        XCTAssertEqual(cost.dollars, 2.0, accuracy: 0.000_001)
        XCTAssertEqual(Cost.zero, try Cost(tokens: 0, microcents: 0))

        var running = cost
        running += try Cost(tokens: 500, microcents: 100_000_000)
        XCTAssertEqual(running, try Cost(tokens: 1_500, microcents: 300_000_000))
        XCTAssertEqual(
            running.scaled(byPercent: 50),
            try Cost(tokens: 750, microcents: 150_000_000)
        )

        XCTAssertThrowsError(try Cost(tokens: -1, microcents: 0)) { error in
            XCTAssertEqual(error as? EstimatorError, .negativeCost(tokens: -1, microcents: 0))
        }
        XCTAssertThrowsError(try Cost(tokens: 0, microcents: -2)) { error in
            XCTAssertEqual(error as? EstimatorError, .negativeCost(tokens: 0, microcents: -2))
        }
    }

    func testInputShapeBucketsByBinaryMagnitude() {
        XCTAssertEqual(InputShape.bucket(for: 0), 0)
        XCTAssertEqual(InputShape.bucket(for: -10), 0)
        XCTAssertEqual(InputShape.bucket(for: 1), 1)
        XCTAssertEqual(InputShape.bucket(for: 2), 2)
        XCTAssertEqual(InputShape.bucket(for: 3), 2)
        XCTAssertEqual(InputShape.bucket(for: 1_000), InputShape.bucket(for: 1_023))
        XCTAssertNotEqual(InputShape.bucket(for: 1_000), InputShape.bucket(for: 4_000))

        let shape = InputShape(model: "m", taskKind: "triage", inputTokens: 1_000)
        XCTAssertEqual(shape.description, "m/triage/b10")
        XCTAssertEqual(shape, InputShape(model: "m", taskKind: "triage", inputTokens: 1_020))
        XCTAssertNotEqual(shape, InputShape(model: "m", taskKind: "other", inputTokens: 1_000))
    }

    func testStepForecastAndVerdictAreComparableAndPrintable() {
        let step = StepForecast(step: 1, contextTokens: 10, outputTokens: 2, compactedBefore: false)
        XCTAssertEqual(
            step,
            StepForecast(step: 1, contextTokens: 10, outputTokens: 2, compactedBefore: false)
        )
        XCTAssertEqual(ForecastVerdict.within.description, "within")
        XCTAssertEqual(ForecastVerdict.overrun.description, "overrun")
        XCTAssertEqual(ForecastVerdict.overestimate.description, "overestimate")
    }

    func testForecastIDPrintsItsOrdinal() {
        XCTAssertEqual(ForecastID(7).description, "forecast#7")
        XCTAssertEqual(ForecastID(7), ForecastID(7))
    }

    func testCalibrationSnapshotAveragesAndReportsEmptyHistory() {
        let shape = InputShape(model: "m", taskKind: "k", inputTokens: 100)
        let empty = CalibrationSnapshot.empty(for: shape)
        XCTAssertFalse(empty.hasHistory)
        XCTAssertEqual(empty.samples, 0)

        var record = Calibration(firstErrorPercent: 40)
        record.record(errorPercent: -20)
        let snapshot = record.snapshot(for: shape)
        XCTAssertTrue(snapshot.hasHistory)
        XCTAssertEqual(snapshot.samples, 2)
        XCTAssertEqual(snapshot.meanAbsoluteErrorPercent, 30)
        XCTAssertEqual(snapshot.meanSignedErrorPercent, 10)
    }
}
