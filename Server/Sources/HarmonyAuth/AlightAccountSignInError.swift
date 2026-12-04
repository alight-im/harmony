/// Why an Alight Account sign-in was refused.
public enum AlightAccountSignInError: Error, Sendable, Equatable, CustomStringConvertible {
  /// The access token itself was not accepted.
  case token(AlightAccountTokenError)
  /// The server is still starting.
  case starting
  /// The person has no link and new accounts are off
  /// (`accounts.allowNew` in the live config), so the operator can link them first.
  case unlinked
  /// The account's Alight programs could not be recorded.
  case programsNotRecorded(underlying: String)
  /// The account link could not be read.
  case linkUnreadable(underlying: String)
  /// The new account link could not be written.
  case linkNotWritten(underlying: String)

  public var description: String {
    switch self {
    case .token(let error): "alight account token refused: \(error)"
    case .starting: "the server is starting; try again"
    case .unlinked: "this Alight Account is not linked to a Harmony account yet; try again shortly"
    case .programsNotRecorded(let error): "sign in failed; try again (programs write failed: \(error))"
    case .linkUnreadable(let error): "sign in failed; try again (link read failed: \(error))"
    case .linkNotWritten(let error): "sign in failed; try again (link write failed: \(error))"
    }
  }
}
