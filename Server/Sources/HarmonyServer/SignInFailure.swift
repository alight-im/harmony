/// A model sign-in that cannot go on, with what to tell the person.
enum SignInFailure: Error, Sendable {
  case usesAPIKey(provider: String)
  case stateMissing
  case accountNotNamed
  case noClientID
  case noIDToken
  case planNotUsable

  var message: String {
    switch self {
    case .usesAPIKey(let provider): "\(provider) uses an API key instead of browser sign-in."
    case .stateMissing: "The sign-in came back without its state. Try again."
    case .accountNotNamed: "Claude did not name the account. Try again."
    case .noClientID: "OpenAI did not issue a client id. Try again."
    case .noIDToken: "OpenAI sent no ID token. Try again."
    case .planNotUsable: "This OpenAI plan cannot be used directly by apps."
    }
  }
}
