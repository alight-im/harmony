import HarmonyCore
import KwiftDB
import Testing

/// The chat made to try the app with (docs/DATA.md, Test chats).
@Suite("Test chats")
struct TestChatTests {
  @Test("fifty messages in one branch, the caller's own, and never over a chat that exists", .timeLimit(.minutes(1)))
  func create() async throws {
    let at: Int64 = 1_763_000_000_000
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    func create() async throws -> Bool {
      let number = try await replica.mutate(
        name: HarmonyMutationName.testChatCreate.rawValue,
        arguments: try ValueEncoder().encode(ConversationTarget(conversation: "c", at: at)))
      guard case .value? = SyncHarness.outcome(number, in: try await harness.sync(replica)) else { return false }
      return true
    }
    #expect(try await create())
    #expect(try await !create())
    let (chat, branch) = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      let chat = try await rows.find(ConversationRecord.Key(owner: "ada", conversation: "c"))
      var (branch, next) = ([MessageRecord](), chat?.activeLeaf)
      while let id = next,
        let message = try await rows.find(MessageRecord.Key(owner: "ada", conversation: "c", message: id))
      {
        branch.append(message)
        next = message.parent
      }
      return (chat, branch)
    }
    let listed = try #require(chat)
    let entry = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationIndexRecord(listed).key)
    }
    #expect(entry != nil, "the chat shows in the list")
    #expect(chat?.runState == .idle && chat?.kind == .chat && chat?.isListed == true)
    #expect(branch.count == TestChatMutations.count)
    #expect(branch.first?.role == .assistant && branch.first?.created == at)
    #expect(branch.last?.role == .user)
    #expect(branch.allSatisfy { $0.state == .sent && $0.text.count > 500 })
  }
}
