import XCTest
@testable import CostEstimatorKit

final class ReconcileTests: XCTestCase {
    func testAForecastWithinToleranceIsRecordedAsSuchAndMovesToSettled() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(try Fixtures.simplePlan())
        let settled = try await estimator.reconcile(
            forecast.id,
            actual: try TokenUsage(input: 5_100, output: 400),
            steps: 4
        )

        XCTAssertEqual(settled.verdict, .within)
        XCTAssertEqual(settled.tokenErrorPercent, 10)
        XCTAssertEqual(settled.id, forecast.id)
        XCTAssertEqual(settled.forecastTokens, forecast.tokens)
        XCTAssertEqual(settled.forecastCost, forecast.expected)
        XCTAssertEqual(settled.calibration.samples, 1)

        let outstanding = await estimator.outstandingCount
        let count = await estimator.settledCount
        XCTAssertEqual(outstanding, 0)
        XCTAssertEqual(count, 1)
    }

    func testAnOverrunAndAnOverestimateAreToldApart() async throws {
        let estimator = try Fixtures.estimator()

        let high = try await estimator.forecast(try Fixtures.simplePlan(taskKind: "high"))
        let overrun = try await estimator.reconcile(
            high.id,
            actual: try TokenUsage(input: 7_000, output: 1_000),
            steps: 4
        )
        XCTAssertEqual(overrun.verdict, .overrun)
        XCTAssertEqual(overrun.tokenErrorPercent, 60)
        XCTAssertEqual(overrun.costErrorPercent, 81)
        XCTAssertEqual(overrun.actualCost, try Cost(tokens: 8_000, microcents: 3_600_000))

        let low = try await estimator.forecast(try Fixtures.simplePlan(taskKind: "low"))
        let overestimate = try await estimator.reconcile(
            low.id,
            actual: try TokenUsage(input: 1_600, output: 400),
            steps: 4
        )
        XCTAssertEqual(overestimate.verdict, .overestimate)
        XCTAssertEqual(overestimate.tokenErrorPercent, -60)
        XCTAssertLessThan(overestimate.costErrorPercent, 0)
    }

    func testAZeroForecastHasNoPercentageToBeWrongBy() async throws {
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
        let settled = try await estimator.reconcile(
            forecast.id,
            actual: TokenUsage.zero,
            steps: 1
        )
        XCTAssertEqual(settled.tokenErrorPercent, 0)
        XCTAssertEqual(settled.costErrorPercent, 0)
        XCTAssertEqual(settled.verdict, .within)
    }

    func testAForecastSettlesExactlyOnceAndOnlyIfItExists() async throws {
        let estimator = try Fixtures.estimator()
        let forecast = try await estimator.forecast(try Fixtures.simplePlan())
        let actual = try TokenUsage(input: 4_600, output: 400)

        await assertEstimatorError(.unknownForecast(ForecastID(99))) {
            _ = try await estimator.reconcile(ForecastID(99), actual: actual, steps: 1)
        }
        await assertEstimatorError(.nonPositiveSteps(0)) {
            _ = try await estimator.reconcile(forecast.id, actual: actual, steps: 0)
        }

        _ = try await estimator.reconcile(forecast.id, actual: actual, steps: 4)
        await assertEstimatorError(.alreadyReconciled(forecast.id)) {
            _ = try await estimator.reconcile(forecast.id, actual: actual, steps: 4)
        }
    }

    func testReconcilingTeachesThePredictorPerStepRatherThanPerRun() async throws {
        let predictor = try EMAOutputLengthPredictor(alphaPercent: 100)
        let estimator = try Fixtures.estimator(predictor: predictor)
        let plan = try Fixtures.simplePlan()
        let forecast = try await estimator.forecast(plan)

        // The run stopped after 2 of the planned 4 steps, producing 900 output tokens.
        _ = try await estimator.reconcile(
            forecast.id,
            actual: try TokenUsage(input: 2_100, output: 900),
            steps: 2
        )
        let learned = await predictor.learnedOutputTokens(for: plan.shape)
        XCTAssertEqual(learned, 450, "900 over 2 steps, not 900 over the 4 that were planned")
    }

    func testTheBandStaysAtThePriorUntilEnoughRunsBackIt() async throws {
        let policy = try ForecastPolicy(
            priorSpreadPercent: 40,
            tolerancePercent: 20,
            minimumSamplesForSpread: 2,
            maximumSpreadPercent: 200
        )
        let estimator = try Fixtures.estimator(policy: policy)

        let first = try await estimator.forecast(try Fixtures.simplePlan())
        XCTAssertEqual(first.spreadPercent, 40)
        XCTAssertEqual(first.calibrationSamples, 0)
        XCTAssertFalse(first.isCalibrated)
        XCTAssertEqual(first.low, first.expected.scaled(byPercent: 60))
        XCTAssertEqual(first.high, first.expected.scaled(byPercent: 140))

        // +20%, then -10%: mean absolute error 15, mean signed error 5.
        _ = try await estimator.reconcile(
            first.id,
            actual: try TokenUsage(input: 5_600, output: 400),
            steps: 4
        )
        let second = try await estimator.forecast(try Fixtures.simplePlan())
        XCTAssertEqual(second.spreadPercent, 40, "one sample is not yet enough")

        _ = try await estimator.reconcile(
            second.id,
            actual: try TokenUsage(input: 4_100, output: 400),
            steps: 4
        )
        let third = try await estimator.forecast(try Fixtures.simplePlan())
        XCTAssertEqual(third.spreadPercent, 15)
        XCTAssertEqual(third.calibrationSamples, 2)
        XCTAssertTrue(third.isCalibrated)
        XCTAssertEqual(third.low, third.expected.scaled(byPercent: 85))
        XCTAssertEqual(third.high, third.expected.scaled(byPercent: 115))

        let record = await estimator.calibration(for: third.shape)
        XCTAssertEqual(record.samples, 2)
        XCTAssertEqual(record.meanAbsoluteErrorPercent, 15)
        XCTAssertEqual(record.meanSignedErrorPercent, 5)
    }

    func testAMeasuredBandIsCappedSoOneWildRunCannotWidenItForever() async throws {
        let policy = try ForecastPolicy(
            priorSpreadPercent: 0,
            tolerancePercent: 0,
            minimumSamplesForSpread: 1,
            maximumSpreadPercent: 5
        )
        let estimator = try Fixtures.estimator(policy: policy)
        let first = try await estimator.forecast(try Fixtures.simplePlan())
        _ = try await estimator.reconcile(
            first.id,
            actual: try TokenUsage(input: 7_600, output: 400),
            steps: 4
        )
        let second = try await estimator.forecast(try Fixtures.simplePlan())
        XCTAssertEqual(second.spreadPercent, 5, "measured 60% error, capped at the policy's 5%")
    }

    func testASpreadWiderThanTheEstimateFloorsTheLowEdgeAtZero() async throws {
        let policy = try ForecastPolicy(
            priorSpreadPercent: 150,
            tolerancePercent: 20,
            minimumSamplesForSpread: 3,
            maximumSpreadPercent: 200
        )
        let estimator = try Fixtures.estimator(policy: policy)
        let forecast = try await estimator.forecast(try Fixtures.simplePlan())
        XCTAssertEqual(forecast.low, Cost.zero, "a band cannot reach below free")
        XCTAssertEqual(forecast.high, forecast.expected.scaled(byPercent: 250))
    }

    func testAnUnseenShapeReportsAnEmptyRecordRatherThanFailing() async throws {
        let estimator = try Fixtures.estimator()
        let shape = InputShape(model: "m", taskKind: "never-run", inputTokens: 10)
        let record = await estimator.calibration(for: shape)
        XCTAssertEqual(record, CalibrationSnapshot.empty(for: shape))
        XCTAssertFalse(record.hasHistory)
    }

    func testConcurrentForecastsEachGetTheirOwnIdentifier() async throws {
        let estimator = try Fixtures.estimator()
        let identifiers = await withTaskGroup(of: ForecastID?.self) { group in
            for index in 0..<24 {
                group.addTask {
                    let plan = try? Fixtures.simplePlan(taskKind: "shape-\(index % 3)")
                    guard let plan else { return nil }
                    return try? await estimator.forecast(plan).id
                }
            }
            var seen: Set<ForecastID> = []
            for await identifier in group {
                if let identifier { seen.insert(identifier) }
            }
            return seen
        }
        XCTAssertEqual(identifiers.count, 24, "no two concurrent forecasts share a handle")
        let outstanding = await estimator.outstandingCount
        XCTAssertEqual(outstanding, 24)
    }
}
