import AI
import ModelBoard

/// A model's list price in US dollars per million tokens, as models.dev
/// gives it (docs/DATA.md, Accounts: Spend and the plan's windows).
public struct ModelPrice: Sendable, Equatable {
  public var input: Double
  public var output: Double
  /// Cached input read; nil prices it as input.
  public var cacheRead: Double?
  /// Input written to the cache; nil prices it as input.
  public var cacheWrite: Double?

  public init(input: Double, output: Double, cacheRead: Double? = nil, cacheWrite: Double? = nil) {
    self.input = input
    self.output = output
    self.cacheRead = cacheRead
    self.cacheWrite = cacheWrite
  }

  /// The price of a model with no known price.
  public static let unknown = ModelPrice(input: 3, output: 15)

  /// What `usage` on `service` costs, in micro-dollars.
  ///
  /// Anthropic reports input without the cached tokens; the others count
  /// cached tokens inside input, so they are taken out before input is
  /// priced.
  public func micros(of usage: Usage, on service: Service) -> Int64 {
    let read = usage.cacheReadTokens ?? 0
    let written = usage.cacheWriteTokens ?? 0
    let reported = usage.inputTokens ?? 0
    let fresh = service == .anthropic ? reported : max(0, reported - read - written)
    // Dollars per million tokens is micro-dollars per token.
    let total = Double(fresh) * input + Double(read) * (cacheRead ?? input)
      + Double(written) * (cacheWrite ?? input) + Double(usage.outputTokens ?? 0) * output
    return Int64(total.rounded())
  }
}
