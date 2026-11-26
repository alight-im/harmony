import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// A temporary conversation stays out of history until it is saved.
@Suite("Temporary chats")
struct TemporaryChatTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("a temporary conversation is left out of history until it is kept", .timeLimit(.minutes(1)))
  func keptJoinsHistory() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    _ = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(
        command: "k1", conversation: "c1",
        newConversation: NewConversation(title: "Secret", temporary: .unpersonalized),
        message: "m1", parent: nil, text: "hi", at: Self.at)
    ))
    try await harness.sync(replica)

    let listed = { try await harness.server.change { run in
      try await HarmonyRows(run).conversationPage(owner: "ada", after: nil, size: 50).map(\.conversation.conversation)
    } }
    let stored = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: "c1"))
    }
    #expect(stored?.temporary == .unpersonalized)
    #expect(try await listed().isEmpty)

    _ = try await replica.mutate(name: HarmonyMutationName.conversationSave.rawValue, arguments: try ValueEncoder().encode(
      ConversationSave(conversation: "c1", keep: true, at: Self.at + 1)
    ))
    try await harness.sync(replica)
    let kept = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: "c1"))
    }
    #expect(kept?.temporary == nil)
    #expect(try await listed() == ["c1"])
    await harness.close()
  }
}
