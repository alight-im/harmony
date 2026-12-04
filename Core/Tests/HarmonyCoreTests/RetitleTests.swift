import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// `harmony-conversation-retitle` records a `title` command for one of the
/// caller's conversations (docs/DATA.md, Titles).
@Suite("Retitle requests")
struct RetitleTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("a retitle request queues a title command for the conversation", .timeLimit(.minutes(1)))
  func queuesTitleCommand() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await Self.startConversation(replica, harness)

    let request = try await Self.retitle(replica, command: "t1", conversation: "c1")
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(request, in: events) == .value(.bool(true)))
    let command = try await harness.server.change { run in
      try await HarmonyRows(run).find(CommandRecord.Key(owner: "ada", command: "t1"))
    }
    #expect(command?.kind == .title)
    #expect(command?.conversation == "c1")
    #expect(command?.state == .queued)
    await harness.close()
  }

  @Test("a request for an unknown conversation, another account's, or a used command id is refused", .timeLimit(.minutes(1)))
  func refusals() async throws {
    let harness = try await SyncHarness()
    let ada = try await harness.replica("ada")
    try await Self.startConversation(ada, harness)

    let unknown = try await Self.retitle(ada, command: "t1", conversation: "nope")
    #expect(SyncHarness.outcome(unknown, in: try await harness.sync(ada)) == .failure("no such conversation"))

    let reused = try await Self.retitle(ada, command: "k1", conversation: "c1")
    #expect(SyncHarness.outcome(reused, in: try await harness.sync(ada)) == .failure("request already exists"))

    let bob = try await harness.replica("bob")
    let foreign = try await Self.retitle(bob, command: "t2", conversation: "c1")
    #expect(SyncHarness.outcome(foreign, in: try await harness.sync(bob)) == .failure("no such conversation"))
    await harness.close()
  }

  static func startConversation(_ replica: Replica, _ harness: SyncHarness) async throws {
    try await SendTests.createProject(replica, harness)
    _ = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(
        command: "k1", conversation: "c1", newConversation: NewConversation(project: "p1", title: "Hello"),
        message: "m1", parent: nil, text: "hi", at: at)
    ))
    try await harness.sync(replica)
  }

  static func retitle(_ replica: Replica, command: String, conversation: String) async throws -> Number {
    try await replica.mutate(
      name: HarmonyMutationName.conversationRetitle.rawValue,
      arguments: try ValueEncoder().encode(RetitleConversation(command: command, conversation: conversation, at: at)))
  }
}
