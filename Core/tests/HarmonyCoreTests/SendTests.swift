import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// `harmony-send` records the user's message and a reply command, and the
/// queries show them only to their owner.
@Suite("Sending")
struct SendTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("the first message creates the conversation, the message and a queued reply", .timeLimit(.minutes(1)))
  func firstMessage() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await Self.createProject(replica, harness)

    let (messagesQuery, _) = try await harness.subscribe(replica, .messages, try ValueEncoder().encode(MessagesQuery(conversation: "c1")))
    let send = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(
        command: "k1", conversation: "c1",
        newConversation: NewConversation(project: "p1", title: "Hello"),
        message: "m1", parent: nil, text: "hi there",
        modelRoute: ModelRoute(provider: "anthropic", model: "claude"), at: Self.at
      )
    ))
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(send, in: events) == .value(.text("m1")))

    let messages = try ValueDecoder().decode([MessageRecord].self, from: try #require(SyncHarness.latest(messagesQuery, in: events)))
    #expect(messages.map(\.text) == ["hi there"])
    #expect(messages.first?.role == .user)

    let command = try await harness.server.change { run in
      try await HarmonyRows(run).find(CommandRecord.Key(owner: "ada", command: "k1"))
    }
    #expect(command?.kind == .reply)
    #expect(command?.message == "m1")
    #expect(command?.state == .queued)
    #expect(command?.modelRoute == ModelRoute(provider: "anthropic", model: "claude"))
    await harness.close()
  }

  @Test("a second send while a reply is queued is refused", .timeLimit(.minutes(1)))
  func busyConversation() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await Self.createProject(replica, harness)
    _ = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(command: "k1", conversation: "c1", newConversation: NewConversation(project: "p1", title: "Hello"),
                  message: "m1", parent: nil, text: "one", at: Self.at)
    ))
    try await harness.sync(replica)
    let second = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(command: "k2", conversation: "c1", message: "m2", parent: "m1", text: "two", at: Self.at + 1)
    ))
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(second, in: events) == .failure("a reply is already running"), "got \(String(describing: SyncHarness.outcome(second, in: events)))")
    await harness.close()
  }

  @Test("another account sees none of the owner's conversations", .timeLimit(.minutes(1)))
  func ownerIsolation() async throws {
    let harness = try await SyncHarness()
    let ada = try await harness.replica("ada")
    try await Self.createProject(ada, harness)
    _ = try await ada.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(command: "k1", conversation: "c1", newConversation: NewConversation(project: "p1", title: "Private"),
                  message: "m1", parent: nil, text: "secret", at: Self.at)
    ))
    try await harness.sync(ada)

    let bob = try await harness.replica("bob")
    let (_, conversations) = try await harness.subscribe(bob, .conversations)
    #expect(try ValueDecoder().decode([ConversationRecord].self, from: try #require(conversations)).isEmpty)
    let (_, messages) = try await harness.subscribe(bob, .messages, try ValueEncoder().encode(MessagesQuery(conversation: "c1")))
    #expect(try ValueDecoder().decode([MessageRecord].self, from: try #require(messages)).isEmpty)
    await harness.close()
  }

  static func createProject(_ replica: Replica, _ harness: SyncHarness) async throws {
    let number = try await replica.mutate(name: HarmonyMutationName.projectSave.rawValue, arguments: try ValueEncoder().encode(
      ProjectSave(project: "p1", title: "Personal", at: at)
    ))
    let events = try await harness.sync(replica)
    guard case .value? = SyncHarness.outcome(number, in: events) else {
      Issue.record("project not created: \(String(describing: SyncHarness.outcome(number, in: events)))")
      return
    }
  }
}
