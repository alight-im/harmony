import HarmonyCore
import KwiftDB
import Testing

struct PinnedConversationTests {
  @Test(.timeLimit(.minutes(1))) func firstPageCarriesOldPinsWithoutChangingTheCursor() async throws {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for i in 1...152 {
        var row = ConversationRecord(owner: "ada", conversation: String(i), title: "Chat", created: 1, updated: Int64(i))
        if i == 1 || i == 151 { row.pinned = Int64(i) }
        try await rows.save(row)
      }
      var hidden = ConversationRecord(owner: "bob", conversation: "1", title: "Private", created: 1, updated: 1)
      hidden.pinned = 3
      try await rows.save(hidden)
    }
    let first = try await harness.server.change { run in
      try await HarmonyRows(run).navigationPage(owner: "ada", after: nil)
    }
    #expect(first.conversations.count == 51)
    #expect(first.conversations.allSatisfy { $0.owner == "ada" })
    #expect(first.conversations.filter { $0.pinned != nil }.map(\.conversation) == ["151", "1"])
    let cursor = try #require(first.next)
    let next = try await harness.server.change { run in
      try await HarmonyRows(run).navigationPage(owner: "ada", after: cursor)
    }
    #expect(next.conversations.count == 50)
    #expect(next.conversations.first?.conversation == "102")
    #expect(next.conversations.last?.conversation == "53")

    let key = ConversationRecord.Key(owner: "ada", conversation: "1")
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      var row = try #require(try await rows.find(key))
      row.archived = 4
      try await rows.save(row)
      #expect(try await rows.navigationPage(owner: "ada", after: nil).conversations.count == 50)
      row.archived = nil
      row.pinned = 8
      try await rows.save(row)
      #expect(try await rows.navigationPage(owner: "ada", after: nil).conversations.last?.pinned == 8)
      row.pinned = nil
      try await rows.save(row)
      #expect(try await rows.navigationPage(owner: "ada", after: nil).conversations.count == 50)
      row.pinned = 9
      try await rows.save(row)
      try await rows.remove(key)
      #expect(try await rows.navigationPage(owner: "ada", after: nil).conversations.count == 50)
    }
  }
}
