import HarmonyCore
import Testing
@testable import HarmonyClient

@MainActor
struct ConversationPageTests {
  private func row(_ id: String, owner: String = "alice", updated: Int64 = 1) -> ConversationRecord {
    ConversationRecord(owner: owner, conversation: id, title: id, created: 1, updated: updated)
  }

  @Test func reconnectPreservesRowsUntilConfirmed() {
    let full = ConversationPage(conversations: [row("new", updated: 3), row("old")], next: "older")
    let partial = ConversationPage(conversations: [row("old", updated: 4)], next: nil)
    let empty = ConversationPage(conversations: [], next: nil)
    let result = ConversationListModel.reconciled(previous: full, incoming: partial, synced: false)
    #expect(result.conversations == [row("old", updated: 4), row("new", updated: 3)])
    #expect(result.next == full.next)
    #expect(ConversationListModel.reconciled(previous: full, incoming: empty, synced: false) == full)
    #expect(ConversationListModel.reconciled(previous: full, incoming: empty, synced: true) == empty)
    #expect(ConversationListModel.reconciled(previous: full, incoming: partial, synced: true) == partial)
    let other = ConversationPage(conversations: [row("other", owner: "bob")], next: nil)
    #expect(ConversationListModel.reconciled(previous: full, incoming: other, synced: false) == other)
  }

  @Test func reconnectAcrossLongHistory() {
    let clock = ContinuousClock()
    var total = 0
    let elapsed = clock.measure {
      for page in 0..<2000 {
        let rows = (0..<50).map { row("\(page)-\($0)") }
        let previous = ConversationPage(conversations: rows, next: nil)
        let local = ConversationPage(conversations: [rows[0]], next: nil)
        total += ConversationListModel.reconciled(previous: previous, incoming: local, synced: false).conversations.count
      }
    }
    #expect(total == 100_000)
    print("Reconciled \(total) navigation rows in \(elapsed)")
  }
}
