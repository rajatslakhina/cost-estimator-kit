/// Every way a forecast can be refused rather than guessed at.
///
/// The package throws instead of clamping. A plan with a negative step count or a compaction
/// threshold below its own floor is not a plan with an unusual shape — it is a caller bug, and
/// silently rounding it to something buildable produces a number that looks authoritative and
/// means nothing.
public enum EstimatorError: Error, Equatable, CustomStringConvertible {
    case negativeTokens(input: Int, output: Int)
    case negativeCost(tokens: Int, microcents: Int)
    case negativeRate(ModelID)
    case duplicateModel(ModelID)
    case unknownModel(ModelID)
    case nonPositiveSteps(Int)
    case negativeToolCalls(Int)
    case percentOutOfRange(name: String, value: Int)
    case negativeConfiguration(name: String, value: Int)
    case compactionThresholdTooLow(threshold: Int, floor: Int)
    case unknownForecast(ForecastID)
    case alreadyReconciled(ForecastID)
    case emptyTaskKind

    public var description: String {
        switch self {
        case let .negativeTokens(input, output):
            return "token counts must be >= 0, got \(input) in / \(output) out"
        case let .negativeCost(tokens, microcents):
            return "cost must be >= 0 on both axes, got \(tokens) tokens / \(microcents) microcents"
        case let .negativeRate(model):
            return "price rates for \(model) must be >= 0"
        case let .duplicateModel(model):
            return "\(model) is priced more than once in this price book"
        case let .unknownModel(model):
            return "\(model) has no entry in this price book"
        case let .nonPositiveSteps(steps):
            return "a plan must run at least one step, got \(steps)"
        case let .negativeToolCalls(count):
            return "tool calls per step must be >= 0, got \(count)"
        case let .percentOutOfRange(name, value):
            return "\(name) must be within 0...100, got \(value)"
        case let .negativeConfiguration(name, value):
            return "\(name) must be >= its minimum, got \(value)"
        case let .compactionThresholdTooLow(threshold, floor):
            return "compaction threshold \(threshold) is at or below its own floor \(floor)"
        case let .unknownForecast(id):
            return "no forecast is outstanding under \(id)"
        case let .alreadyReconciled(id):
            return "\(id) was already reconciled; a forecast settles once"
        case .emptyTaskKind:
            return "task kind must not be empty"
        }
    }
}
