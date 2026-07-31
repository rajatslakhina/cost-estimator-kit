import CostEstimatorKit
import Foundation

/// Illustrative rates, not a price feed.
///
/// The model names here are deliberately generic. Quoting a real vendor's number in a demo that
/// nobody re-checks is how a stale price ends up cited as fact. What matters for the arithmetic is
/// the *shape* of real pricing, and these keep it: output costs 5x input, and the flagship costs
/// roughly 12x the economy model.
enum Catalogue {
    static let flagship = ModelID("flagship-frontier")
    static let economy = ModelID("economy-fast")

    static func priceBook() throws -> PriceBook {
        try PriceBook([
            (flagship, try ModelPrice(
                model: flagship,
                inputPerMillion: 300_000_000,      // $3.00 / M tokens
                outputPerMillion: 1_500_000_000,   // $15.00 / M tokens
                cachedInputPerMillion: 30_000_000  // $0.30 / M tokens
            )),
            (economy, try ModelPrice(
                model: economy,
                inputPerMillion: 25_000_000,      // $0.25 / M tokens
                outputPerMillion: 125_000_000,    // $1.25 / M tokens
                cachedInputPerMillion: 2_500_000  // $0.025 / M tokens
            ))
        ])
    }
}

func usd(_ cost: Cost) -> String {
    String(format: "$%.6f", cost.dollars)
}

func pad(_ text: String, _ width: Int) -> String {
    text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
}

func rule(_ title: String) {
    print("")
    print("── \(title) " + String(repeating: "─", count: max(0, 66 - title.count)))
}

/// A stand-in for the run that actually happens, so the demo has something real to reconcile
/// against. Same transcript-accumulation rule as the forecast, driven by a true output length the
/// forecast does not know.
func simulateRun(plan: WorkloadPlan, trueOutputPerStep: Int, steps: Int) throws -> TokenUsage {
    var context = plan.openingContextTokens
    var input = 0
    var output = 0
    let toolTokens = plan.toolCallsPerStep * plan.toolResultTokens
    for step in 1...steps {
        input += context
        output += trueOutputPerStep
        guard step < steps else { continue }
        let grown = context + trueOutputPerStep + toolTokens
        if let compaction = plan.compaction, grown > compaction.thresholdTokens {
            context = plan.openingContextTokens + compaction.retainedTokens
        } else {
            context = grown
        }
    }
    return try TokenUsage(input: input, output: output)
}
