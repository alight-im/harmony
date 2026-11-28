/// Arguments of `harmony-conversation-upgrade`: the person switches one of
/// their chats to Work (docs/DATA.md, Chats that switch to Work).
public struct ConversationUpgrade: Codable, Sendable, Equatable {
  public var conversation: String
  /// The Work folder's `path`, or nil for Cloud.
  public var folder: String?
  public var at: Int64

  public init(conversation: String, folder: String?, at: Int64) {
    self.conversation = conversation
    self.folder = folder
    self.at = at
  }
}
