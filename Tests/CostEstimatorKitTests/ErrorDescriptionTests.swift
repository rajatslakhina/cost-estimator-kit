import XCTest
@testable import CostEstimatorKit

final class ErrorDescriptionTests: XCTestCase {
    /// Every case, because an error nobody can read is an error nobody acts on.
    func testEveryErrorDescribesItselfSpecifically() {
        let cases: [EstimatorError] = [
            .negativeTokens(input: -1, output: -2),
            .negativeCost(tokens: -3, microcents: -4),
            .negativeRate(ModelID("m")),
            .duplicateModel(ModelID("m")),
            .unknownModel(ModelID("m")),
            .nonPositiveSteps(0),
            .negativeToolCalls(-1),
            .percentOutOfRange(name: "cacheHitPercent", value: 101),
            .negativeConfiguration(name: "retainedTokens", value: -1),
            .compactionThresholdTooLow(threshold: 10, floor: 20),
            .unknownForecast(ForecastID(3)),
            .alreadyReconciled(ForecastID(4)),
            .emptyTaskKind
        ]

        let rendered = cases.map(\.description)
        XCTAssertEqual(Set(rendered).count, cases.count, "no two errors read the same")
        for text in rendered {
            XCTAssertFalse(text.isEmpty)
        }

        XCTAssertEqual(
            EstimatorError.negativeTokens(input: -1, output: -2).description,
            "token counts must be >= 0, got -1 in / -2 out"
        )
        XCTAssertEqual(
            EstimatorError.negativeCost(tokens: -3, microcents: -4).description,
            "cost must be >= 0 on both axes, got -3 tokens / -4 microcents"
        )
        XCTAssertEqual(
            EstimatorError.negativeRate(ModelID("m")).description,
            "price rates for m must be >= 0"
        )
        XCTAssertEqual(
            EstimatorError.duplicateModel(ModelID("m")).description,
            "m is priced more than once in this price book"
        )
        XCTAssertEqual(
            EstimatorError.unknownModel(ModelID("m")).description,
            "m has no entry in this price book"
        )
        XCTAssertEqual(
            EstimatorError.nonPositiveSteps(0).description,
            "a plan must run at least one step, got 0"
        )
        XCTAssertEqual(
            EstimatorError.negativeToolCalls(-1).description,
            "tool calls per step must be >= 0, got -1"
        )
        XCTAssertEqual(
            EstimatorError.percentOutOfRange(name: "cacheHitPercent", value: 101).description,
            "cacheHitPercent must be within 0...100, got 101"
        )
        XCTAssertEqual(
            EstimatorError.negativeConfiguration(name: "retainedTokens", value: -1).description,
            "retainedTokens must be >= its minimum, got -1"
        )
        XCTAssertEqual(
            EstimatorError.compactionThresholdTooLow(threshold: 10, floor: 20).description,
            "compaction threshold 10 is at or below its own floor 20"
        )
        XCTAssertEqual(
            EstimatorError.unknownForecast(ForecastID(3)).description,
            "no forecast is outstanding under forecast#3"
        )
        XCTAssertEqual(
            EstimatorError.alreadyReconciled(ForecastID(4)).description,
            "forecast#4 was already reconciled; a forecast settles once"
        )
        XCTAssertEqual(EstimatorError.emptyTaskKind.description, "task kind must not be empty")
    }
}
