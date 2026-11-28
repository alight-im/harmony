/// The arguments of `harmony-librarian-ask`: a request for the librarian
/// (docs/DATA.md, Asking the librarian).
public struct LibrarianAskStart: Codable, Sendable, Equatable {
  /// The ask's id, made by the caller, so a repeated call finds it.
  public var ask: String
  /// The conversation whose script asks; nil when none does.
  public var conversation: String?
  public var request: String
  public var at: Int64

  public init(ask: String, conversation: String?, request: String, at: Int64) {
    self.ask = ask
    self.conversation = conversation
    self.request = request
    self.at = at
  }
}
