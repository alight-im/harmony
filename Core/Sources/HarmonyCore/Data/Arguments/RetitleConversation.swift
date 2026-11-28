/// Arguments of `harmony-conversation-retitle`: asks the worker to name a
/// conversation again (docs/DATA.md, Titles).
public struct RetitleConversation: Codable, Sendable, Equatable {
  /// The id of the title command the request records.
  public var command: String
  public var conversation: String
  public var at: Int64

  public init(command: String, conversation: String, at: Int64) {
    self.command = command
    self.conversation = conversation
    self.at = at
  }
}
