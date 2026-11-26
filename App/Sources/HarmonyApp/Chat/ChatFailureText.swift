import Foundation
import HarmonyClient

/// Words for a failure the conversation shows in its notice.
enum ChatFailureText {
  /// A short sentence for `error`.
  static func text(for error: any Error) -> String {
    guard let error = error as? HarmonyError else { return "Something went wrong: \(error.localizedDescription)" }
    return switch error {
    case .replyAlreadyRunning: "Harmony is still answering. Wait for the reply or stop it."
    case .signInRequired: "Sign in again to continue."
    case .notFound(let subject): "That \(name(of: subject)) no longer exists."
    case .alreadyExists(let subject): "That \(name(of: subject)) already exists."
    case .emptyMessage: "Write something to send."
    case .messageTooLong: "That message is too long."
    case .refused(let reason): "The server refused the request: \(reason)."
    case .unexpectedAnswer: "The server's answer was not understood."
    }
  }

  private static func name(of subject: HarmonyError.Subject) -> String {
    switch subject {
    case .conversation: "conversation"
    case .project: "project"
    case .message, .parentMessage: "message"
    case .command: "request"
    }
  }
}
