import XCTest
@testable import CostEstimatorKit

enum Fixtures {
    static let flagship = ModelID("flagship")
    static let economy = ModelID("economy")

    static func priceBook() throws -> PriceBook {
        try PriceBook([
            (flagship, try ModelPrice(
                model: flagship,
                inputPerMillion: 300_000_000,
                outputPerMillion: 1_500_000_000,
                cachedInputPerMillion: 30_000_000
            )),
            (economy, try ModelPrice(
                model: economy,
                inputPerMillion: 25_000_000,
                outputPerMillion: 125_000_000
            ))
        ])
    }

    /// A four-step loop with no tools, no cache, no retries — the arithmetic is hand-checkable.
    static func simplePlan(
        steps: Int = 4,
        toolCallsPerStep: Int = 0,
        toolResultTokens: Int = 0,
        output: Int = 100,
        retry: Int = 0,
        cache: Int = 0,
        compaction: CompactionPolicy? = nil,
        taskKind: String = "unit"
    ) throws -> WorkloadPlan {
        try WorkloadPlan(
            model: flagship,
            taskKind: taskKind,
            systemTokens: 400,
            promptTokens: 600,
            steps: steps,
            toolCallsPerStep: toolCallsPerStep,
            toolResultTokens: toolResultTokens,
            expectedOutputTokensPerStep: output,
            retryOverheadPercent: retry,
            cacheHitPercent: cache,
            compaction: compaction
        )
    }

    static func estimator(
        predictor: OutputLengthPredictor = FixedOutputPredictor(),
        policy: ForecastPolicy = .default
    ) throws -> CostEstimator {
        CostEstimator(priceBook: try priceBook(), predictor: predictor, policy: policy)
    }
}

func assertEstimatorError(
    _ expected: EstimatorError,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ body: () async throws -> Void
) async {
    do {
        try await body()
        XCTFail("expected \(expected), but nothing was thrown", file: file, line: line)
    } catch let error as EstimatorError {
        XCTAssertEqual(error, expected, file: file, line: line)
    } catch {
        XCTFail("expected \(expected), got \(error)", file: file, line: line)
    }
}
