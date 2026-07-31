import CostEstimatorKit

/// One call. The case everybody's mental model is calibrated on.
func singleCallSection(_ estimator: CostEstimator) async throws -> Cost {
    rule("1. One call — the case the intuition is built on")
    let plan = try WorkloadPlan(
        model: Catalogue.flagship,
        taskKind: "answer",
        systemTokens: 900,
        promptTokens: 1_400,
        steps: 1,
        expectedOutputTokensPerStep: 600
    )
    let forecast = try await estimator.forecast(plan)
    print("plan      1 step, no tools, 2,300 in / 600 out expected")
    print("forecast  \(forecast.tokens)  →  \(usd(forecast.expected))")
    print("band      \(usd(forecast.low)) … \(usd(forecast.high))  (±\(forecast.spreadPercent)%, prior)")
    print("naive     matches exactly at 1 step: \(forecast.naiveUnderstatementPercent)% of naive")
    return forecast.expected
}

/// The same intuition applied to a loop, which is where it stops working.
func agentLoopSection(_ estimator: CostEstimator) async throws -> Cost {
    rule("2. Twelve steps — where the flat estimate breaks")
    let plan = try WorkloadPlan(
        model: Catalogue.flagship,
        taskKind: "triage",
        systemTokens: 4_000,
        promptTokens: 1_200,
        steps: 12,
        toolCallsPerStep: 2,
        toolResultTokens: 800,
        expectedOutputTokensPerStep: 350
    )
    let forecast = try await estimator.forecast(plan)
    print("plan      12 steps, 2 tool calls/step, 800 tokens per tool result")
    print("")
    print(pad("step", 8) + pad("context in", 14) + pad("out", 8))
    for step in forecast.steps where step.step % 4 == 1 || step.step == 12 {
        print(pad("\(step.step)", 8) + pad("\(step.contextTokens)", 14) + pad("\(step.outputTokens)", 8))
    }
    print("")
    print("flat estimate      \(forecast.naiveTokens)  — every step priced like the first")
    print("accumulating       \(forecast.tokens)")
    print("understatement     the real forecast is \(forecast.naiveUnderstatementPercent)% of the flat one")
    print("cost               \(usd(forecast.expected))   band \(usd(forecast.low)) … \(usd(forecast.high))")
    return forecast.expected
}

/// The transcript is resent every step, so cache pricing is not a rounding detail.
func cacheSection(_ estimator: CostEstimator) async throws -> Cost {
    rule("3. Prompt cache — the resend is the whole bill")
    var costs: [(Int, Cost)] = []
    for hitRate in [0, 50, 90] {
        let plan = try WorkloadPlan(
            model: Catalogue.flagship,
            taskKind: "triage-cached",
            systemTokens: 4_000,
            promptTokens: 1_200,
            steps: 12,
            toolCallsPerStep: 2,
            toolResultTokens: 800,
            expectedOutputTokensPerStep: 350,
            cacheHitPercent: hitRate
        )
        costs.append((hitRate, try await estimator.forecast(plan).expected))
    }
    for (hitRate, cost) in costs {
        let share = costs.isEmpty ? 100 : cost.microcents * 100 / costs[0].1.microcents
        print(pad("cache hit \(hitRate)%", 20) + pad(usd(cost), 14) + "\(share)% of uncached")
    }
    return costs.reduce(Cost.zero) { $0 + $1.1 }
}

/// Growth is not unbounded in a real deployment, and a forecast that says it is gets thrown out.
func compactionSection(_ estimator: CostEstimator) async throws -> Cost {
    rule("4. Compaction — the cap that has to be modelled too")
    let uncapped = try WorkloadPlan(
        model: Catalogue.flagship,
        taskKind: "long-run",
        systemTokens: 4_000,
        promptTokens: 1_200,
        steps: 30,
        toolCallsPerStep: 2,
        toolResultTokens: 800,
        expectedOutputTokensPerStep: 350
    )
    let capped = try WorkloadPlan(
        model: Catalogue.flagship,
        taskKind: "long-run",
        systemTokens: 4_000,
        promptTokens: 1_200,
        steps: 30,
        toolCallsPerStep: 2,
        toolResultTokens: 800,
        expectedOutputTokensPerStep: 350,
        compaction: try CompactionPolicy(thresholdTokens: 40_000, retainedTokens: 3_000)
    )
    let without = try await estimator.forecast(uncapped)
    let with = try await estimator.forecast(capped)
    print("30 steps, no compaction   \(without.tokens)   \(usd(without.expected))")
    print("30 steps, compacting      \(with.tokens)   \(usd(with.expected))")
    print("compactions fired         \(with.compactionCount)")
    let saved = try Cost(
        tokens: 0,
        microcents: without.expected.microcents - with.expected.microcents
    )
    print("difference                \(usd(saved)) — a forecast ignoring it is wrong high")
    return without.expected + with.expected
}
