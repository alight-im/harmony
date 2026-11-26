/// Which model answers: a provider and one of its model ids.
///
/// Stored inside conversations, commands and preferences as a nested
/// document.
public struct ModelRoute: Codable, Sendable, Hashable {
  /// The provider id, such as `anthropic` or `openai`.
  public var provider: String
  /// The model id within the provider.
  public var model: String

  public init(provider: String, model: String) {
    self.provider = provider
    self.model = model
  }
}
