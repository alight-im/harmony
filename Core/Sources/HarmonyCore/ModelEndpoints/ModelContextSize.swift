/// The context size of one model of a custom endpoint, as its model list gave
/// it or as the person set it.
public struct ModelContextSize: Codable, Sendable, Equatable {
  public var model: String
  public var tokens: Int64

  public init(model: String, tokens: Int64) {
    self.model = model
    self.tokens = tokens
  }
}
