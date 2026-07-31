/// The result of walking a plan's transcript forward, step by step.
struct TranscriptWalk {
    let steps: [StepForecast]
    let tokens: TokenUsage
    let compactionCount: Int
}

/// The model at the centre of the package: an agent loop resends its transcript.
///
/// Step 1 sends the system block and the prompt. Step 2 sends that *plus* step 1's answer plus
/// whatever the tools returned. Step 20 sends everything. Input tokens therefore grow roughly
/// quadratically in the number of steps, while the estimate most people write by hand — "one call,
/// times twenty" — grows linearly. That single modelling difference is where the factor-of-several
/// surprises in agent bills come from, and it is arithmetic rather than machine learning.
///
/// Compaction is the other half. Once the transcript crosses its threshold it collapses back to the
/// system block, the prompt, and whatever summary survives — which caps the growth, but only if the
/// forecast models it. A forecast that ignores compaction on a long run is wrong in the opposite
/// direction, and just as useless.
enum ContextGrowth {
    static func walk(plan: WorkloadPlan, outputTokensPerStep: Int) -> TranscriptWalk {
        var steps: [StepForecast] = []
        steps.reserveCapacity(plan.steps)

        let toolTokens = plan.toolCallsPerStep * plan.toolResultTokens
        var context = plan.openingContextTokens
        var inputTotal = 0
        var outputTotal = 0
        var compactions = 0
        var compactedBefore = false

        for step in 1...plan.steps {
            steps.append(
                StepForecast(
                    step: step,
                    contextTokens: context,
                    outputTokens: outputTokensPerStep,
                    compactedBefore: compactedBefore
                )
            )
            inputTotal += context
            outputTotal += outputTokensPerStep

            // Nothing is resent after the final step, so nothing grows and nothing compacts.
            guard step < plan.steps else { continue }

            let grown = context + outputTokensPerStep + toolTokens
            if let compaction = plan.compaction, grown > compaction.thresholdTokens {
                context = plan.openingContextTokens + compaction.retainedTokens
                compactions += 1
                compactedBefore = true
            } else {
                context = grown
                compactedBefore = false
            }
        }

        return TranscriptWalk(
            steps: steps,
            tokens: TokenUsage(unchecked: inputTotal, outputTotal),
            compactionCount: compactions
        )
    }
}
