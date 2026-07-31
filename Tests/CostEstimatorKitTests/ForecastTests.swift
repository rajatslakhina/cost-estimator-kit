import XCTest
@testable import CostEstimatorKit

final class ForecastTests: XCTestCase {
    /// 1,000 opening tokens, +100 output per step, four steps: 1000 + 1100 + 1200 + 1300.
    func testInputAccumulatesAcrossStepsRatherThanRepeating() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(try Fixtures.simplePlan())

        XCTAssertEqual(forecast.tokens, try TokenUsage(input: 4_600, output: 400))
        XCTAssertEqual(forecast.steps.map(\.contextTokens), [1_000, 1_100, 1_200, 1_300])
        XCTAssertEqual(forecast.steps.map(\.step), [1, 2, 3, 4])
        XCTAssertEqual(forecast.steps.map(\.outputTokens), [100, 100, 100, 100])
        XCTAssertFalse(forecast.steps.contains { $0.compactedBefore })
        XCTAssertEqual(forecast.compactionCount, 0)
    }

    func testCostIsPricedFromTheAccumulatedTokens() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(try Fixtures.simplePlan())

        // 4,600 input at 300 microcents each, 400 output at 1,500 each.
        XCTAssertEqual(forecast.expected, try Cost(tokens: 5_000, microcents: 1_980_000))
        XCTAssertEqual(forecast.id, ForecastID(1))
        XCTAssertEqual(forecast.shape.taskKind, "unit")
    }

    func testTheFlatEstimateIsCarriedAlongsideForContrast() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(try Fixtures.simplePlan())

        XCTAssertEqual(forecast.naiveTokens, try TokenUsage(input: 4_000, output: 400))
        XCTAssertEqual(forecast.naiveUnderstatementPercent, 113)

        let single = try await estimator.forecast(try Fixtures.simplePlan(steps: 1))
        XCTAssertEqual(single.naiveTokens, single.tokens, "at one step the two models agree")
        XCTAssertEqual(single.naiveUnderstatementPercent, 100)
    }

    func testAnEmptyPlanHasNoRatioToReportAndSaysSoAsOneHundred() async throws {
        let estimator = try Fixtures.estimator()
        let plan = try WorkloadPlan(
            model: Fixtures.flagship,
            taskKind: "empty",
            systemTokens: 0,
            promptTokens: 0,
            steps: 1,
            expectedOutputTokensPerStep: 0
        )
        let forecast = try await estimator.forecast(plan)
        XCTAssertEqual(forecast.tokens, TokenUsage.zero)
        XCTAssertEqual(forecast.expected, Cost.zero)
        XCTAssertEqual(forecast.naiveUnderstatementPercent, 100)
    }

    func testToolResultsEnterTheTranscriptOnceEachStep() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(
            try Fixtures.simplePlan(toolCallsPerStep: 2, toolResultTokens: 50)
        )
        XCTAssertEqual(forecast.steps.map(\.contextTokens), [1_000, 1_200, 1_400, 1_600])
        XCTAssertEqual(forecast.tokens.input, 5_200)
    }

    func testCompactionCollapsesTheTranscriptAndIsCounted() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(
            try Fixtures.simplePlan(
                compaction: try CompactionPolicy(thresholdTokens: 1_250, retainedTokens: 0)
            )
        )
        XCTAssertEqual(forecast.steps.map(\.contextTokens), [1_000, 1_100, 1_200, 1_000])
        XCTAssertEqual(forecast.steps.map(\.compactedBefore), [false, false, false, true])
        XCTAssertEqual(forecast.compactionCount, 1)
        XCTAssertEqual(forecast.tokens.input, 4_300)
    }

    func testRetryOverheadScalesBothAxes() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(try Fixtures.simplePlan(retry: 25))
        XCTAssertEqual(forecast.tokens, try TokenUsage(input: 5_750, output: 500))
        XCTAssertEqual(forecast.naiveTokens, try TokenUsage(input: 5_000, output: 500))
    }

    func testCachedInputIsChargedAtTheCachedRate() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(try Fixtures.simplePlan(cache: 50))

        // 2,300 fresh at 300 + 2,300 cached at 30 + 400 output at 1,500.
        XCTAssertEqual(forecast.expected.microcents, 1_359_000)
        XCTAssertEqual(forecast.tokens.total, 5_000, "caching changes the price, not the tokens")
    }

    func testAModelWithNoPriceIsRefusedRatherThanAssumedFree() async throws {
        let estimator = try Fixtures.estimator()
        let plan = try WorkloadPlan(
            model: ModelID("unpriced"),
            taskKind: "unit",
            systemTokens: 10,
            promptTokens: 10,
            steps: 1,
            expectedOutputTokensPerStep: 10
        )
        await assertEstimatorError(.unknownModel(ModelID("unpriced"))) {
            _ = try await estimator.forecast(plan)
        }
        let outstanding = await estimator.outstandingCount
        XCTAssertEqual(outstanding, 0, "a refused forecast leaves nothing outstanding")
    }

    func testIdentifiersIncrementAndForecastsStayOutstandingUntilSettled() async throws {
        let estimator = try Fixtures.estimator()
        let first = try await estimator.forecast(try Fixtures.simplePlan())
        let second = try await estimator.forecast(try Fixtures.simplePlan())
        XCTAssertEqual(first.id, ForecastID(1))
        XCTAssertEqual(second.id, ForecastID(2))

        let outstanding = await estimator.outstandingCount
        let settled = await estimator.settledCount
        XCTAssertEqual(outstanding, 2)
        XCTAssertEqual(settled, 0)
    }

    func testDirectChargingIsAvailableAndValidatesItsCacheRate() async throws {
        let estimator = try Fixtures.estimator()
        let usage = try TokenUsage(input: 1_000, output: 100)
        let cost = try await estimator.charge(usage, model: Fixtures.flagship)
        XCTAssertEqual(cost, try Cost(tokens: 1_100, microcents: 450_000))

        await assertEstimatorError(.percentOutOfRange(name: "cacheHitPercent", value: 101)) {
            _ = try await estimator.charge(usage, model: Fixtures.flagship, cacheHitPercent: 101)
        }
        await assertEstimatorError(.unknownModel(ModelID("nope"))) {
            _ = try await estimator.charge(usage, model: ModelID("nope"))
        }
    }

    func testAPredictorWithHistoryOverridesThePlanPrior() async throws {
        let predictor = try EMAOutputLengthPredictor(alphaPercent: 100)
        let estimator = try Fixtures.estimator(predictor: predictor)
        let plan = try Fixtures.simplePlan()

        await predictor.observe(shape: plan.shape, outputTokens: 500)
        let forecast = try await estimator.forecast(plan)
        XCTAssertEqual(forecast.steps.map(\.outputTokens), [500, 500, 500, 500])
        XCTAssertEqual(forecast.tokens.output, 2_000)
    }
}
