import Foundation

/// Why linking a model login did not finish, worded for the person.
struct ModelLoginSignInFailure: LocalizedError {
  let message: String

  init(_ message: String) {
    self.message = message
  }

  var errorDescription: String? { message }
}
