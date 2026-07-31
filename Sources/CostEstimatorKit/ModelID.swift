/// The identifier a price is looked up by.
///
/// A `String` would work and would also let `"gpt-4o"` and `"claude-sonnet"` be compared to a
/// tenant name or a task label without the compiler minding. Forecasting mixes several string-keyed
/// namespaces at once — model, task kind, tenant — and a wrapper costs nothing to keep them apart.
public struct ModelID: Hashable, Sendable, CustomStringConvertible, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public var description: String { rawValue }
}
