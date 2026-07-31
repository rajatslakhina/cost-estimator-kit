# CostEstimatorKit

Forecast what an LLM agent run will cost **before** it runs, then learn from how wrong the forecast was.

Swift 6, actor-based, zero dependencies, 42 tests at 100% line coverage.

![Architecture](architecture.svg)

## The problem

A budget guard has to decide before the response arrives, so it decides against an estimate. That estimate has to come from somewhere, and in most codebases it comes from a constant somebody picked once.

The constant is usually wrong in the same direction, for the same reason: **an agent loop resends its transcript on every step**. Step 1 sends the system block and the prompt. Step 12 sends those plus eleven answers plus every tool result that came back along the way. Input tokens grow roughly quadratically in the number of steps, while the estimate written by hand grows linearly.

The demo prices the same twelve-step plan both ways:

```
flat estimate      62400 in / 4200 out  — every step priced like the first
accumulating       191100 in / 4200 out
understatement     the real forecast is 293% of the flat one
```

That gap is arithmetic, not machine learning. It just has to be modelled.

## What it does

Give it a **plan** — the loop shape you already decided on before dispatching — and it returns a priced **band** with a per-step breakdown:

```swift
let estimator = CostEstimator(priceBook: try priceBook())

let plan = try WorkloadPlan(
    model: "flagship-frontier",
    taskKind: "triage",
    systemTokens: 4_000,
    promptTokens: 1_200,
    steps: 12,
    toolCallsPerStep: 2,
    toolResultTokens: 800,
    expectedOutputTokensPerStep: 350,
    cacheHitPercent: 90
)

let forecast = try await estimator.forecast(plan)
forecast.expected          // 195300 tokens / 17192700 microcents
forecast.low ... .high     // the band, not a point
forecast.steps             // context in / out, step by step
forecast.compactionCount   // how often the transcript collapsed
```

Then, once the run finishes, tell it what actually happened:

```swift
let settled = try await estimator.reconcile(forecast.id, actual: usage, steps: 12)
settled.verdict            // .within / .overrun / .overestimate
settled.tokenErrorPercent  // signed
settled.calibration        // samples, mean absolute error, bias
```

A forecast settles exactly once. Reconciling the same handle twice throws rather than double-counting the residual.

## What it models

| Effect | Why it is in here |
|---|---|
| Transcript accumulation | The dominant input-side cost in any loop, and the one flat estimates miss |
| Tool results | Every result re-enters context on the following step and stays there |
| Compaction | Growth is not unbounded in production, and a forecast that says it is gets thrown out |
| Prompt cache | Cache reads are a fraction of the fresh rate, and the resend is most of the bill |
| Retry overhead | Work that was planned once and ran more than once |
| Output-length drift | The one input that cannot be derived from the plan, so it is learned |

## The one thing it cannot compute

Input tokens are countable before the call. Output tokens are a property of an answer that does not exist yet.

So output length is a protocol, not a constant:

```swift
public protocol OutputLengthPredictor: Sendable {
    func predictedOutputTokens(for shape: InputShape, fallback: Int) async -> Int
    func observe(shape: InputShape, outputTokens: Int) async
}
```

Two come in the box. `FixedOutputPredictor` always takes the caller's prior and never learns, which is what a CI budget check or an approval screen wants, because it produces the same number twice. `EMAOutputLengthPredictor` keeps an exponential moving average per shape, so a prompt revision or a model swap is absorbed in a few runs instead of a few hundred.

History is keyed by `InputShape` — model, task kind, and the binary magnitude of the input. Bucketing by magnitude is what gives history somewhere to accumulate: exact token counts would make every run a unique key and nothing would ever be learned.

Five runs against a prior of 200 when reality is closer to 700:

```
run  predicted                 actual                    err    band    verdict
1    52800 in / 1600 out       66800 in / 5600 out       33%    ±40%    overrun
2    66800 in / 5600 out       73800 in / 7600 out       12%    ±40%    within
3    70300 in / 6600 out       64000 in / 4800 out       -10%   ±40%    within
4    67136 in / 5696 out       71840 in / 7040 out       8%     ±18%    within
5    69488 in / 6368 out       65120 in / 5120 out       -7%    ±15%    within
```

The band starts at the configured prior and is replaced by measured error once a shape has enough history to have earned it.

## Two learners, one job each

Reconciliation feeds two things, and they are kept apart on purpose:

- the **predictor** learns output length, which sharpens the point estimate
- the **calibration record** learns dispersion, which sets the width of the band

The record also measures signed bias, and reports it without acting on it. A persistent +30% means the plans being submitted understate the work — a fact about the caller, not the estimator. Silently correcting for it while the predictor is learning from the same runs would leave two feedback loops chasing each other and a forecast nobody could explain.

## Money is an integer

Costs are integer **microcents** (1e-8 of a dollar), never `Double` dollars. A forecast exists to be compared against a cap, and floating point makes that comparison approximate at exactly the moment it has to be exact.

Rates are microcents per million tokens, because that is the unit vendors publish. A $3.00-per-million input rate is `300_000_000`, which divides to a clean 300 microcents per token. Division truncates toward zero, which is stated rather than hidden: a forecast that rounded up on each of forty steps would be wrong in a direction nobody chose.

## Pairing with the rest of the toolkit

`CostEstimatorKit` predicts. [`QuotaGovernorKit`](https://github.com/rajatslakhina/quota-governor-kit) enforces. The units line up so a forecast hands straight over:

```swift
let forecast = try await estimator.forecast(plan)
let hold = try QuotaGovernorKit.Cost(
    tokens: forecast.expected.tokens,
    microcents: forecast.expected.microcents
)
```

Neither package imports the other. It also sits alongside [`TokenMeterKit`](https://github.com/rajatslakhina/token-meter-kit) for measured usage, [`AgentLoopKit`](https://github.com/rajatslakhina/agent-loop-kit) for the loop being priced, and [`ProviderGatewayKit`](https://github.com/rajatslakhina/foundation-model-provider-gateway) for the routing underneath.

## What it refuses

A plan that cannot be priced is not priced. Nothing is clamped into shape:

```
zero steps                        refused: a plan must run at least one step, got 0
compaction below its own floor    refused: compaction threshold 4500 is at or below its own floor 5000
unpriced model                    refused: never-priced has no entry in this price book
settling the same forecast twice  refused: forecast#1 was already reconciled; a forecast settles once
```

## Install

```swift
.package(url: "https://github.com/rajatslakhina/cost-estimator-kit.git", from: "1.0.0")
```

```swift
.product(name: "CostEstimatorKit", package: "cost-estimator-kit")
```

Requires Swift 5.10 or later. macOS 13+, iOS 16+, tvOS 16+, watchOS 9+.

## Demo

```bash
swift run CostDemo
```

Eight scenarios end to end: a single call, the twelve-step loop, cache pricing, compaction, retry overhead, the five-run learning loop, the handoff to a budget governor, and the refusals.

![Demo output](demo.svg)

## Determinism

No clock, no network, no Foundation dependency in the library target. The same plans against the same history produce the same numbers on every machine, which is what makes a forecast testable, diffable in CI, and safe to print on an approval screen.

## Quality gates

| Gate | Result |
|---|---|
| `swift build` | 0 warnings, 0 errors |
| `swift test` | 42 tests, 0 failures |
| Line coverage | 100.00% (465/465) |
| Region coverage | 100.00% (166/166) |
| Function coverage | 100.00% (71/71) |
| `swiftlint --strict` | 0 violations, 21 files |

## License

MIT
