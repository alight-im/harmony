import Foundation
import HarmonyClient
import HarmonyCore

/// How a reply ended.
enum ReplyOutcome: Sendable {
  case finished
  case failed(String)
  case cancelled
}

/// Follows a conversation's reply, printing it as it streams, until the
/// conversation is idle again with a new reply that ended.
///
/// - Parameters:
///   - before: The ids of the messages that existed before the reply was
///     asked for; the reply is the assistant message that is not among them.
///   - printer: Prints the reply as it changes.
func followReply(
  in conversation: String,
  on connection: HarmonyConnection,
  before: Set<String>,
  printer: ReplyPrinter
) async throws -> ReplyOutcome {
  var printer = printer
  var row: ConversationRecord?
  var reply: MessageRecord?
  var sawRunning = false
  return try await watchConversation(conversation, on: connection) { change in
    switch change {
    case .conversation(let record):
      row = record
      if record?.runState != .idle { sawRunning = true }
    case .messages(let messages):
      try printer.show(messages)
      reply = messages.filter { $0.role == .assistant && !before.contains($0.message) }
        .max { ($0.created, $0.message) < ($1.created, $1.message) }
    case .failed(let error):
      throw error
    }
    guard let row, row.runState == .idle else { return nil }
    if let reply, reply.state != .streaming {
      switch reply.state {
      case .failed: return .failed(reply.failure ?? row.failure ?? "no reason given")
      case .cancelled: return .cancelled
      case .sent, .streaming: return .finished
      }
    }
    // Idle with no new reply after running: it failed before writing one.
    if sawRunning, let failure = row.failure { return .failed(failure) }
    return nil
  }
}

extension ReplyOutcome {
  /// Ends the command: nothing when the reply finished, else the failure.
  func check() throws {
    switch self {
    case .finished: return
    case .failed(let failure): throw AccountFailure.replyFailed(failure)
    case .cancelled: throw AccountFailure.replyFailed("the reply was stopped")
    }
  }
}
