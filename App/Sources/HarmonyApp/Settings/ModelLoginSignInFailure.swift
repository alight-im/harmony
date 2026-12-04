import Foundation

/// Why linking a model login did not finish, worded for the person.
enum ModelLoginSignInFailure: LocalizedError {
  /// The provider is linked with a key, not in the browser.
  case usesAPIKey(provider: String)
  /// The server did not open the sign-in, with its reason when it gave one.
  case notStarted(reason: String?)
  /// The server could not finish the sign-in, with its reason when it gave one.
  case notLinked(reason: String?)

  var errorDescription: String? {
    switch self {
    case .usesAPIKey(let provider): "\(provider) uses an API key instead of browser sign-in."
    case .notStarted(let reason): reason ?? "The server could not start the sign-in. Try again."
    case .notLinked(let reason): reason ?? "The sign-in did not finish. Try again."
    }
  }
}
