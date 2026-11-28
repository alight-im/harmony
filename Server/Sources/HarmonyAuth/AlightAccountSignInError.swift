/// Why an Alight Account sign-in was refused.
public enum AlightAccountSignInError: Error, Sendable, Equatable, CustomStringConvertible {
  /// The access token itself was not accepted.
  case token(AlightAccountTokenError)
  /// The server is still starting.
  case starting
  /// The person's email address could not be read.
  case email(AlightAccountEmailError)
  /// The person's email address is not verified, so it links to nothing.
  case unverifiedEmail
  /// Clerk could not be asked whether the person already has an account.
  case clerkUnavailable(String)
  /// Several Clerk users have the person's verified address.
  case ambiguous
  /// The links could not be read or written.
  case unavailable(String)

  public var description: String {
    switch self {
    case .token(let error): "alight account token refused: \(error)"
    case .starting: "the server is starting; try again"
    case .email(let error): "alight account email unavailable: \(error)"
    case .unverifiedEmail: "verify your Alight Account's email address, then sign in again"
    case .clerkUnavailable(let error): "account linking is unavailable; try again (\(error))"
    case .ambiguous: "several Harmony accounts have this email address; contact support"
    case .unavailable(let error): "sign in failed; try again (\(error))"
    }
  }
}
