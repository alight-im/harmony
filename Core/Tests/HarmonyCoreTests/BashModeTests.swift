import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// Bash mode is durable per-conversation state behind the `host_machine`
/// entitlement (docs/BASH_MODE.md).
@Suite("Bash mode")
struct BashModeTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("the first message saves the per-conversation choice and saving false clears it", .timeLimit(.minutes(1)))
  func durablePerConversation() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      try await HarmonyRows(run).save(AccountRecord(
        owner: "ada", tier: BuiltInPlans.defaultID, grants: [Entitlement.hostMachine.rawValue], created: Self.at))
    }
    _ = try await harness.subscribe(replica, .account)

    let send = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(
        command: "k1", conversation: "c1",
        newConversation: NewConversation(title: "Computer", bashMode: true),
        message: "m1", parent: nil, text: "inspect the computer", at: Self.at)
    ))
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(send, in: events) == .value(.text("m1")))
    var conversation = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: "c1"))
    }
    #expect(conversation?.bashMode == true)

    _ = try await replica.mutate(name: HarmonyMutationName.conversationSave.rawValue, arguments: try ValueEncoder().encode(
      ConversationSave(conversation: "c1", bashMode: false, at: Self.at + 1)
    ))
    _ = try await harness.sync(replica)
    conversation = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: "c1"))
    }
    #expect(conversation?.bashMode == nil)
    await harness.close()
  }

  @Test("the host_machine entitlement is required to turn bash mode on", .timeLimit(.minutes(1)))
  func entitlementRequired() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let send = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(
        command: "k1", conversation: "c1",
        newConversation: NewConversation(title: "Computer", bashMode: true),
        message: "m1", parent: nil, text: "inspect the computer", at: Self.at)
    ))
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(send, in: events) == .failure("Your plan doesn't include bash mode."))
    let conversation = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: "c1"))
    }
    #expect(conversation == nil)
    await harness.close()
  }
}
