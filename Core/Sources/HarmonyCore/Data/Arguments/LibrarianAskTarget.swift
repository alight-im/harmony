/// Names one of the caller's librarian asks.
public struct LibrarianAskTarget: Codable, Sendable, Equatable {
  public var ask: String

  public init(ask: String) { self.ask = ask }
}
