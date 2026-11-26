/// Where a sign-in stands (docs/DATA.md, Model logins).
public enum ModelLoginRequestState: String, Codable, Sendable {
  /// Waiting for the server to make the authorize URL.
  case starting
  /// The URL is ready for the browser.
  case open
  /// The app handed back the callback; the server is trading the code.
  case exchanging
  case linked
  case failed

  /// Whether nothing more happens to the request.
  public var isFinal: Bool { self == .linked || self == .failed }
}
