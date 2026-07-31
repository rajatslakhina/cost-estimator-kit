import XCTest
@testable import CostEstimatorKit

final class PlanTests: XCTestCase {
    func testCompactionPolicyRefusesNegativeSizes() {
        XCTAssertThrowsError(
            try CompactionPolicy(thresholdTokens: -1, retainedTokens: 0)
        ) { error in
            XCTAssertEqual(
                error as? EstimatorError,
                .negativeConfiguration(name: "thresholdTokens", value: -1)
            )
        }
        XCTAssertThrowsError(
            try CompactionPolicy(thresholdTokens: 10, retainedTokens: -2)
        ) { error in
            XCTAssertEqual(
                error as? EstimatorError,
                .negativeConfiguration(name: "retainedTokens", value: -2)
            )
        }
        XCTAssertEqual(
            try CompactionPolicy(thresholdTokens: 10, retainedTokens: 2).thresholdTokens,
            10
        )
    }

    func testPlanExposesItsOpeningContextAndHistoryKey() throws {
        let plan = try Fixtures.simplePlan()
        XCTAssertEqual(plan.openingContextTokens, 1_000)
        XCTAssertEqual(
            plan.shape,
            InputShape(model: Fixtures.flagship, taskKind: "unit", inputTokens: 1_000)
        )
        XCTAssertEqual(plan, try Fixtures.simplePlan())
    }

    func testPlanRefusesEveryMalformedField() throws {
        func build(
            taskKind: String = "unit",
            system: Int = 100,
            prompt: Int = 100,
            steps: Int = 2,
            toolCalls: Int = 0,
            toolResult: Int = 0,
            output: Int = 10,
            retry: Int = 0,
            cache: Int = 0,
            compaction: CompactionPolicy? = nil
        ) throws -> WorkloadPlan {
            try WorkloadPlan(
                model: Fixtures.flagship,
                taskKind: taskKind,
                systemTokens: system,
                promptTokens: prompt,
                steps: steps,
                toolCallsPerStep: toolCalls,
                toolResultTokens: toolResult,
                expectedOutputTokensPerStep: output,
                retryOverheadPercent: retry,
                cacheHitPercent: cache,
                compaction: compaction
            )
        }

        let expectations: [(EstimatorError, () throws -> WorkloadPlan)] = [
            (.emptyTaskKind, { try build(taskKind: "") }),
            (.nonPositiveSteps(0), { try build(steps: 0) }),
            (.negativeToolCalls(-1), { try build(toolCalls: -1) }),
            (.negativeTokens(input: -1, output: 100), { try build(system: -1) }),
            (.negativeTokens(input: 100, output: -1), { try build(prompt: -1) }),
            (.negativeTokens(input: -1, output: 10), { try build(toolResult: -1) }),
            (.negativeTokens(input: 0, output: -1), { try build(output: -1) }),
            (.percentOutOfRange(name: "cacheHitPercent", value: 101), { try build(cache: 101) }),
            (.percentOutOfRange(name: "cacheHitPercent", value: -1), { try build(cache: -1) }),
            (
                .percentOutOfRange(name: "retryOverheadPercent", value: -1),
                { try build(retry: -1) }
            ),
            (
                .percentOutOfRange(name: "retryOverheadPercent", value: 101),
                { try build(retry: 101) }
            ),
            (
                .compactionThresholdTooLow(threshold: 200, floor: 200),
                {
                    try build(
                        compaction: try CompactionPolicy(
                            thresholdTokens: 200,
                            retainedTokens: 0
                        )
                    )
                }
            )
        ]

        for (expected, make) in expectations {
            XCTAssertThrowsError(try make()) { error in
                XCTAssertEqual(error as? EstimatorError, expected)
            }
        }
        XCTAssertNoThrow(
            try build(compaction: try CompactionPolicy(thresholdTokens: 201, retainedTokens: 0))
        )
    }

    func testForecastPolicyRefusesIncoherentSettings() throws {
        XCTAssertEqual(ForecastPolicy.default.priorSpreadPercent, 40)
        XCTAssertEqual(ForecastPolicy.default.tolerancePercent, 20)
        XCTAssertEqual(ForecastPolicy.default.minimumSamplesForSpread, 3)
        XCTAssertEqual(ForecastPolicy.default.maximumSpreadPercent, 200)

        let policy = try ForecastPolicy(
            priorSpreadPercent: 10,
            tolerancePercent: 5,
            minimumSamplesForSpread: 2,
            maximumSpreadPercent: 50
        )
        XCTAssertEqual(policy.maximumSpreadPercent, 50)

        let cases: [(EstimatorError, () throws -> ForecastPolicy)] = [
            (
                .percentOutOfRange(name: "priorSpreadPercent", value: -1),
                {
                    try ForecastPolicy(
                        priorSpreadPercent: -1,
                        tolerancePercent: 5,
                        minimumSamplesForSpread: 1,
                        maximumSpreadPercent: 10
                    )
                }
            ),
            (
                .percentOutOfRange(name: "tolerancePercent", value: -3),
                {
                    try ForecastPolicy(
                        priorSpreadPercent: 1,
                        tolerancePercent: -3,
                        minimumSamplesForSpread: 1,
                        maximumSpreadPercent: 10
                    )
                }
            ),
            (
                .negativeConfiguration(name: "minimumSamplesForSpread", value: 0),
                {
                    try ForecastPolicy(
                        priorSpreadPercent: 1,
                        tolerancePercent: 1,
                        minimumSamplesForSpread: 0,
                        maximumSpreadPercent: 10
                    )
                }
            ),
            (
                .percentOutOfRange(name: "maximumSpreadPercent", value: 5),
                {
                    try ForecastPolicy(
                        priorSpreadPercent: 10,
                        tolerancePercent: 1,
                        minimumSamplesForSpread: 1,
                        maximumSpreadPercent: 5
                    )
                }
            )
        ]
        for (expected, make) in cases {
            XCTAssertThrowsError(try make()) { error in
                XCTAssertEqual(error as? EstimatorError, expected)
            }
        }
    }
}
