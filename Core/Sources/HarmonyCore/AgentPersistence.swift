import Foundation

/// The durable storage contract required by the agent harness.
public protocol AgentSessionStore: Sendable {
  /// Loads a conversation, or returns nil when the session has not been created.
  func load(sessionID: String) async throws -> AgentConversation?

  /// Atomically replaces one session's complete conversation snapshot.
  func save(_ conversation: AgentConversation) async throws
}
