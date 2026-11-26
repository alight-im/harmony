/// One row of the `conversation_contexts` table: the token use of a
/// conversation's last model call, which the context meter shows.
public struct ConversationContextRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  public var conversation: String
  /// Prompt tokens, cached ones included.
  public var prompt: Int64
  public var output: Int64
  /// The model that ran the call, or nil when not recorded.
  public var route: ModelRoute?
  /// When the call ended.
  public var at: Int64

  public var id: String { conversation }

  public init(owner: String, conversation: String, prompt: Int64, output: Int64, route: ModelRoute? = nil, at: Int64) {
    self.owner = owner
    self.conversation = conversation
    self.prompt = prompt
    self.output = output
    self.route = route
    self.at = at
  }
}
