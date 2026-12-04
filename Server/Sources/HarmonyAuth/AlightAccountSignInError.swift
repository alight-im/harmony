/// Why an Alight Account sign-in was refused.
public enum AlightAccountSignInError: Error, Sendable, Equatable, CustomStringConvertible {
  /// The access token itself was not accepted.
  case token(AlightAccountTokenError)
  /// The server is still starting.
  case starting
  /// The person has no link and new accounts are off
  /// (`accounts.allowNew` in the live config), so the operator can link them first.
  case unlinked
  /// The links could not be read or written.
  case unavailable(String)

  public var description: String {
    switch self {
    case .token(let error): "alight account token refused: \(error)"
    case .starting: "the server is starting; try again"
    case .unlinked: "this Alight Account is not linked to a Harmony account yet; try again shortly"
    case .unavailable(let error): "sign in failed; try again (\(error))"
    }
  }
}
