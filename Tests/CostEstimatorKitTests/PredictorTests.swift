import XCTest
@testable import CostEstimatorKit

final class PredictorTests: XCTestCase {
    private let shape = InputShape(model: "m", taskKind: "k", inputTokens: 1_000)

    func testFixedPredictorAlwaysReturnsTheFallbackAndNeverLearns() async {
        let predictor = FixedOutputPredictor()
        await predictor.observe(shape: shape, outputTokens: 9_999)
        let value = await predictor.predictedOutputTokens(for: shape, fallback: 42)
        XCTAssertEqual(value, 42)
    }

    func testEMARefusesAnAlphaOutsideZeroToOneHundred() {
        XCTAssertThrowsError(try EMAOutputLengthPredictor(alphaPercent: 101)) { error in
            XCTAssertEqual(
                error as? EstimatorError,
                .percentOutOfRange(name: "alphaPercent", value: 101)
            )
        }
        XCTAssertThrowsError(try EMAOutputLengthPredictor(alphaPercent: -1)) { error in
            XCTAssertEqual(
                error as? EstimatorError,
                .percentOutOfRange(name: "alphaPercent", value: -1)
            )
        }
    }

    func testEMATakesTheFirstObservationWholeThenBlends() async throws {
        let predictor = try EMAOutputLengthPredictor(alphaPercent: 50)
        var observed = await predictor.observedShapeCount
        XCTAssertEqual(observed, 0)
        var learned = await predictor.learnedOutputTokens(for: shape)
        XCTAssertNil(learned)
        var value = await predictor.predictedOutputTokens(for: shape, fallback: 200)
        XCTAssertEqual(value, 200, "with no history the caller's prior stands")

        await predictor.observe(shape: shape, outputTokens: 800)
        learned = await predictor.learnedOutputTokens(for: shape)
        XCTAssertEqual(learned, 800, "the first sample is taken whole, not averaged with a prior")

        await predictor.observe(shape: shape, outputTokens: 400)
        learned = await predictor.learnedOutputTokens(for: shape)
        XCTAssertEqual(learned, 600, "(400 * 50 + 800 * 50) / 100")

        value = await predictor.predictedOutputTokens(for: shape, fallback: 200)
        XCTAssertEqual(value, 600, "history wins over the prior once it exists")
        observed = await predictor.observedShapeCount
        XCTAssertEqual(observed, 1)
    }

    func testEMAKeepsShapesApart() async throws {
        let predictor = try EMAOutputLengthPredictor()
        let other = InputShape(model: "m", taskKind: "different", inputTokens: 1_000)
        await predictor.observe(shape: shape, outputTokens: 800)
        await predictor.observe(shape: other, outputTokens: 50)
        let first = await predictor.learnedOutputTokens(for: shape)
        let second = await predictor.learnedOutputTokens(for: other)
        XCTAssertEqual(first, 800)
        XCTAssertEqual(second, 50)
        let count = await predictor.observedShapeCount
        XCTAssertEqual(count, 2)
    }
}
