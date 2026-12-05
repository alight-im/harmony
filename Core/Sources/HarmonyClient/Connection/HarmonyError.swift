import Foundation

/// Why a mutation did not take effect.
///
/// The server refuses with a text reason (`FunctionFailure.refused`); the
/// reasons Harmony's mutations give are mapped to cases the UI can act on, and
/// any other reason is kept in ``refused(_:)``.
public enum HarmonyError: Error, LocalizedError, Sendable, Equatable {
  /// The conversation already has a reply queued or running.
  case replyAlreadyRunning
  /// The server does not know the caller; credentials are missing or expired.
  case signInRequired
  /// A conversation, project or message the mutation names does not exist.
  case notFound(Subject)
  /// An id the mutation would create is already taken.
  case alreadyExists(Subject)
  /// The message has no text and no attachments.
  case emptyMessage
  /// The message text is longer than the server accepts.
  case messageTooLong
  /// The pending mount changed before a replacement could be saved.
  case mountChanged
  /// The selected Work folder is no longer registered on this computer.
  case mountFolderUnavailable
  /// The server refused for a reason with no case of its own.
  case refused(String)
  /// The server's answer was not what the mutation returns.
  case unexpectedAnswer

  public var errorDescription: String? {
    switch self {
    case .replyAlreadyRunning:
      "Harmony is still answering. Wait for the reply or stop it."
    case .signInRequired:
      "Sign in to your Harmony account again, then try again."
    case .notFound(let subject):
      "That \(name(of: subject)) no longer exists."
    case .alreadyExists(let subject):
      "That \(name(of: subject)) already exists."
    case .emptyMessage:
      "Write something to send."
    case .messageTooLong:
      "That message is too long."
    case .mountChanged:
      "This conversation changed. Reopen it before choosing a folder."
    case .mountFolderUnavailable:
      "Choose an available Work folder on this conversation’s computer."
    case .refused(let reason):
      "The server refused the request: \(reason)."
    case .unexpectedAnswer:
      "The server's answer was not understood."
    }
  }

  private func name(of subject: Subject) -> String {
    switch subject {
    case .conversation: "conversation"
    case .project: "project"
    case .message, .parentMessage: "message"
    case .command: "request"
    }
  }

  /// What a ``notFound(_:)`` or ``alreadyExists(_:)`` is about.
  public enum Subject: Sendable, Equatable {
    case conversation
    case project
    case message
    case parentMessage
    case command
  }

  /// Maps the server's refusal text to a case.
  public init(refusal reason: String) {
    switch reason {
    case "a reply is already running": self = .replyAlreadyRunning
    case "mount_changed": self = .mountChanged
    case "mount_folder_unavailable": self = .mountFolderUnavailable
    case "sign in required": self = .signInRequired
    case "no such conversation": self = .notFound(.conversation)
    case "no such project": self = .notFound(.project)
    case "no such message", "no such message to retry": self = .notFound(.message)
    case "no such parent message": self = .notFound(.parentMessage)
    case "message already exists": self = .alreadyExists(.message)
    case "request already exists": self = .alreadyExists(.command)
    case "message must not be empty": self = .emptyMessage
    case "message too long": self = .messageTooLong
    default: self = .refused(reason)
    }
  }
}
