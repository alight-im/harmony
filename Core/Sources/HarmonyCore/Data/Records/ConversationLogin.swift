/// The login a provider served a conversation with (docs/DATA.md, Model
/// logins).
public struct ConversationLogin: Codable, Sendable, Equatable {
  public var provider: ModelLoginProvider
  public var login: String

  public init(provider: ModelLoginProvider, login: String) {
    self.provider = provider
    self.login = login
  }
}
