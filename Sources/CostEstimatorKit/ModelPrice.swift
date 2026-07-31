/// What one model charges, in microcents per million tokens.
///
/// Per *million* rather than per token because that is the unit vendors publish, and converting at
/// the boundary once beats converting at every call site. A $3.00-per-million input rate is
/// `300_000_000` microcents per million, which divides back to a clean 300 microcents per token —
/// integer arithmetic all the way through, no rounding drift accumulating over a forty-step loop.
///
/// `cachedInput` is separate because a cached prompt read is commonly a fraction of the fresh rate,
/// and an agent loop resends its transcript on every step. Pricing cache reads at the fresh rate is
/// the single easiest way to forecast a number several times larger than the bill.
public struct ModelPrice: Sendable, Equatable {
    public let inputPerMillion: Int
    public let outputPerMillion: Int
    public let cachedInputPerMillion: Int

    /// - Parameter cachedInputPerMillion: pass `nil` to price cache reads at the fresh input rate,
    ///   which is the correct default for a model with no prompt cache.
    public init(
        model: ModelID,
        inputPerMillion: Int,
        outputPerMillion: Int,
        cachedInputPerMillion: Int? = nil
    ) throws {
        let cached = cachedInputPerMillion ?? inputPerMillion
        guard inputPerMillion >= 0, outputPerMillion >= 0, cached >= 0 else {
            throw EstimatorError.negativeRate(model)
        }
        self.inputPerMillion = inputPerMillion
        self.outputPerMillion = outputPerMillion
        self.cachedInputPerMillion = cached
    }

    /// The microcents owed for `tokens` at `rate` per million, truncated toward zero.
    static func charge(tokens: Int, perMillion rate: Int) -> Int {
        tokens * rate / 1_000_000
    }
}

/// A model-to-price table, resolved once and then read without failing.
///
/// Construction rejects a duplicate model rather than letting the later entry win. Two prices for
/// one model in a config file is a merge accident, and picking one of them silently is how a
/// forecast comes out confidently wrong.
public struct PriceBook: Sendable, Equatable {
    private let prices: [ModelID: ModelPrice]

    public init(_ entries: [(ModelID, ModelPrice)]) throws {
        var table: [ModelID: ModelPrice] = [:]
        for (model, price) in entries {
            guard table[model] == nil else { throw EstimatorError.duplicateModel(model) }
            table[model] = price
        }
        self.prices = table
    }

    public var models: [ModelID] { prices.keys.sorted { $0.rawValue < $1.rawValue } }

    public func price(for model: ModelID) throws -> ModelPrice {
        guard let price = prices[model] else { throw EstimatorError.unknownModel(model) }
        return price
    }
}
