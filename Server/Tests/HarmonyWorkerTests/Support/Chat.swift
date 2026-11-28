import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// One account's app: a replica subscribed to a conversation's messages, which
/// sends and stops replies the way the app does.
actor Chat {
  static let owner = "ada"
  static let route = ModelRoute(provider: "anthropic", model: "claude-test")

  let harness: SyncHarness
  let conversation: String
  private let replica: Replica
  private var query: Number?
  private(set) var messages: [MessageRecord] = []

  init(harness: SyncHarness, conversation: String) async throws {
    self.harness = harness
    self.conversation = conversation
    replica = try await harness.replica(Self.owner)
  }

  /// Subscribes to the conversation's messages.
  func open() async throws {
    let subscription = try await replica.subscribe(
      name: HarmonyQueryName.messages.rawValue,
      arguments: try ValueEncoder().encode(MessagesQuery(conversation: conversation))
    )
    query = subscription
    try apply(try await harness.sync(replica))
  }

  /// Sends a user message, creating the conversation with the first one.
  func send(
    command: String, message: String, parent: String? = nil, text: String,
    kind: ConversationKind = .chat, folder: String? = nil
  ) async throws {
    let isFirst = parent == nil
    try await mutate(
      .send,
      SendMessage(
        command: command, conversation: conversation,
        newConversation: isFirst ? NewConversation(title: "Chat", kind: kind, folder: folder) : nil,
        message: message, parent: parent, text: text, modelRoute: Self.route, at: Self.now()
      ))
  }

  /// Asks the worker to stop the conversation's running reply.
  func stop(command: String) async throws {
    try await mutate(.stop, StopReply(command: command, conversation: conversation, at: Self.now()))
  }

  /// Asks for the conversation's title again (`harmony-conversation-retitle`).
  func retitle(command: String) async throws {
    try await mutate(.conversationRetitle, RetitleConversation(command: command, conversation: conversation, at: Self.now()))
  }

  /// Renames the conversation, as the person does.
  func rename(to title: String) async throws {
    try await mutate(.conversationSave, ConversationSave(conversation: conversation, title: title, at: Self.now()))
  }

  /// Syncs the replica and returns the messages it now holds.
  @discardableResult
  func refresh() async throws -> [MessageRecord] {
    try apply(try await harness.sync(replica))
    return messages
  }

  /// The assistant messages the replica holds, oldest first.
  func replies() async throws -> [MessageRecord] {
    try await refresh().filter { $0.role == .assistant }
  }

  /// Milliseconds since 1970, which is how app mutations are timed.
  static func now() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }

  private func mutate<Arguments: Encodable>(_ name: HarmonyMutationName, _ arguments: Arguments) async throws {
    let number = try await replica.mutate(name: name.rawValue, arguments: try ValueEncoder().encode(arguments))
    let events = try await harness.sync(replica)
    try apply(events)
    for case .done(let done, let outcome) in events where done == number {
      if case .failure(let reason) = outcome { throw MutationRefused(name: name.rawValue, reason: reason) }
    }
  }

  private func apply(_ events: [ReplicaEvent]) throws {
    for case .changed(let number, let value) in events where number == query {
      messages = try ValueDecoder().decode([MessageRecord].self, from: value)
    }
  }
}

/// A mutation the server refused.
struct MutationRefused: Error, CustomStringConvertible {
  let name: String
  let reason: String
  var description: String { "\(name) refused: \(reason)" }
}
