/// What happens to the transcript when it outgrows the window.
///
/// `retainedTokens` is the size of whatever survives — a summary, a pinned system block, the last
/// few turns. It is not zero in any real deployment, and modelling it as zero produces a forecast
/// that compacts to nothing and then costs nothing.
public struct CompactionPolicy: Sendable, Equatable {
    public let thresholdTokens: Int
    public let retainedTokens: Int

    public init(thresholdTokens: Int, retainedTokens: Int) throws {
        guard thresholdTokens >= 0 else {
            throw EstimatorError.negativeConfiguration(
                name: "thresholdTokens",
                value: thresholdTokens
            )
        }
        guard retainedTokens >= 0 else {
            throw EstimatorError.negativeConfiguration(
                name: "retainedTokens",
                value: retainedTokens
            )
        }
        self.thresholdTokens = thresholdTokens
        self.retainedTokens = retainedTokens
    }
}

/// The shape of the run being priced, declared before it starts.
///
/// This is the input the package exists for. A prompt on its own prices a single call; almost
/// nothing in production is a single call. What actually determines the bill is the *loop*: how
/// many steps, how many tool results come back into context on each one, how much of the transcript
/// survives compaction, and how often the whole thing is retried.
///
/// Every field is a number the caller already knows, or already decided, before dispatching.
public struct WorkloadPlan: Sendable, Equatable {
    public let model: ModelID
    public let taskKind: String
    public let systemTokens: Int
    public let promptTokens: Int
    public let steps: Int
    public let toolCallsPerStep: Int
    public let toolResultTokens: Int
    public let expectedOutputTokensPerStep: Int
    public let retryOverheadPercent: Int
    public let cacheHitPercent: Int
    public let compaction: CompactionPolicy?

    /// - Parameters:
    ///   - taskKind: what this run *is* — "summarise", "triage", "refactor". Groups history.
    ///   - toolResultTokens: tokens one tool result adds to the transcript, not the tool's own cost.
    ///   - expectedOutputTokensPerStep: the caller's prior, used until the predictor has history.
    ///   - retryOverheadPercent: 0 for no retries, 20 for "a fifth of the work runs twice".
    ///   - cacheHitPercent: the share of input tokens expected to be served from prompt cache.
    public init(
        model: ModelID,
        taskKind: String,
        systemTokens: Int,
        promptTokens: Int,
        steps: Int,
        toolCallsPerStep: Int = 0,
        toolResultTokens: Int = 0,
        expectedOutputTokensPerStep: Int,
        retryOverheadPercent: Int = 0,
        cacheHitPercent: Int = 0,
        compaction: CompactionPolicy? = nil
    ) throws {
        guard !taskKind.isEmpty else { throw EstimatorError.emptyTaskKind }
        guard steps > 0 else { throw EstimatorError.nonPositiveSteps(steps) }
        guard toolCallsPerStep >= 0 else { throw EstimatorError.negativeToolCalls(toolCallsPerStep) }
        guard systemTokens >= 0, promptTokens >= 0 else {
            throw EstimatorError.negativeTokens(input: systemTokens, output: promptTokens)
        }
        guard toolResultTokens >= 0, expectedOutputTokensPerStep >= 0 else {
            throw EstimatorError.negativeTokens(
                input: toolResultTokens,
                output: expectedOutputTokensPerStep
            )
        }
        guard (0...100).contains(cacheHitPercent) else {
            throw EstimatorError.percentOutOfRange(name: "cacheHitPercent", value: cacheHitPercent)
        }
        guard retryOverheadPercent >= 0, retryOverheadPercent <= 100 else {
            throw EstimatorError.percentOutOfRange(
                name: "retryOverheadPercent",
                value: retryOverheadPercent
            )
        }
        if let compaction {
            let floor = systemTokens + promptTokens + compaction.retainedTokens
            guard compaction.thresholdTokens > floor else {
                throw EstimatorError.compactionThresholdTooLow(
                    threshold: compaction.thresholdTokens,
                    floor: floor
                )
            }
        }
        self.model = model
        self.taskKind = taskKind
        self.systemTokens = systemTokens
        self.promptTokens = promptTokens
        self.steps = steps
        self.toolCallsPerStep = toolCallsPerStep
        self.toolResultTokens = toolResultTokens
        self.expectedOutputTokensPerStep = expectedOutputTokensPerStep
        self.retryOverheadPercent = retryOverheadPercent
        self.cacheHitPercent = cacheHitPercent
        self.compaction = compaction
    }

    /// The transcript at step one: the system block plus the prompt, nothing else.
    public var openingContextTokens: Int { systemTokens + promptTokens }

    /// The history key this plan reads from and writes back to.
    public var shape: InputShape {
        InputShape(model: model, taskKind: taskKind, inputTokens: openingContextTokens)
    }
}
