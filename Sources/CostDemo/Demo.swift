import CostEstimatorKit

@main
struct CostDemo {
    static func main() async throws {
        print("CostEstimatorKit — forecast an agent run before it runs, then learn from it")
        print("rates below are illustrative, not a vendor price feed")

        let estimator = CostEstimator(priceBook: try Catalogue.priceBook())

        var total = Cost.zero
        total += try await singleCallSection(estimator)
        total += try await agentLoopSection(estimator)
        total += try await cacheSection(estimator)
        total += try await compactionSection(estimator)
        total += try await retrySection(estimator)
        total += try await learningSection()
        total += try await handoffSection(estimator)
        try await refusalSection()

        rule("Total")
        print("every forecast printed above, added up: \(usd(total))")
        print("outstanding, never reconciled: \(await estimator.outstandingCount)")
    }
}
