import HarmonyCore

/// Arguments of `harmony-conversation-login`: the login `provider` served
/// one of `owner`'s conversations with.
public struct ConversationLoginRecord: Codable, Sendable, Equatable {
  public var owner: String
  public var conversation: String
  public var login: ConversationLogin

  public init(owner: String, conversation: String, login: ConversationLogin) {
    self.owner = owner
    self.conversation = conversation
    self.login = login
  }
}
