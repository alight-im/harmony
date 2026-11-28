/// One model a review runs on, with its effort (docs/REVIEW.md, Settings).
public struct ReviewerChoice: Codable, Sendable, Hashable {
  public var model: ModelRoute
  /// The reasoning effort; nil for the model's default.
  public var thinking: String?

  public init(model: ModelRoute, thinking: String? = nil) {
    self.model = model
    self.thinking = thinking
  }
}
