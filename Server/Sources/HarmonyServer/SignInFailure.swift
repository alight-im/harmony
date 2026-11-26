/// A model sign-in that cannot go on, with what to tell the person.
struct SignInFailure: Error, Sendable {
  let message: String

  init(_ message: String) {
    self.message = message
  }
}
