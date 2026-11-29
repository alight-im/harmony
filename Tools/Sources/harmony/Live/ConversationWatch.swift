import Foundation
import HarmonyClient
import HarmonyCore

/// One change to a watched conversation: its row or its messages.
enum ConversationChange: Sendable {
  case conversation(ConversationRecord?)
  case messages([MessageRecord])
  /// A query failed; the watch ends with this error.
  case failed(any Error)
}

/// Watches a conversation's row and messages together until `body` answers
/// a value, then stops both subscriptions.
///
/// `body` sees every change in order and returns nil to keep watching.
func watchConversation<Answer: Sendable>(
  _ conversation: String,
  on connection: HarmonyConnection,
  until body: (ConversationChange) throws -> Answer?
) async throws -> Answer {
  try await withThrowingTaskGroup(of: Void.self) { group in
    let (changes, continuation) = AsyncStream.makeStream(of: ConversationChange.self, bufferingPolicy: .unbounded)
    group.addTask {
      do {
        for try await row in connection.conversation(conversation).values { continuation.yield(.conversation(row)) }
      } catch {
        continuation.yield(.failed(error))
      }
    }
    group.addTask {
      do {
        for try await messages in connection.messages(in: conversation).values { continuation.yield(.messages(messages)) }
      } catch {
        continuation.yield(.failed(error))
      }
    }
    defer { group.cancelAll() }
    for await change in changes {
      if case .failed(let error) = change { throw error }
      if let answer = try body(change) { return answer }
    }
    throw CancellationError()
  }
}
