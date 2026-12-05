import HarmonyCore
import Testing
@testable import HarmonyClient

@MainActor
struct ConversationPageTests {
  @Test func speculativeTreesRespectPayloadSizeAndPressure() {
    func tree(_ text: String) -> MessageTree {
      MessageTree([MessageRecord(owner: "person", conversation: "one", message: "first", parent: nil,
        role: .user, text: text, state: .sent, created: 1, updated: 1)])
    }
    let small = tree("short")
    let cache = WarmConversations(byteLimit: small.cacheCost * 2)
    let started = ContinuousClock.now
    for id in 0..<10_000 { cache.store(small, isSynced: true, for: String(id)) }
    print("Warm tree replacement", started.duration(to: .now))
    #expect(cache.entry("9997") == nil)
    #expect(cache.entry("9998")?.tree != nil)
    cache.store(tree(String(repeating: "long", count: small.cacheCost)), isSynced: true, for: "9999")
    #expect(cache.entry("9999") == nil)
    #expect(cache.entry("9998")?.tree != nil)
    cache.removeAll()
    #expect(cache.entry("9998") == nil)
  }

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

  @Test func reconnectKeepsPinsBeyondTheDateWindow() {
    var old = row("pinned")
    old.pinned = 2
    let dates = (3...52).reversed().map { row(String($0), updated: Int64($0)) }
    let full = ConversationPage(conversations: dates + [old], next: "older")
    let partial = ConversationPage(conversations: [row("new", updated: 53)], next: nil)
    let merged = ConversationListModel.reconciled(previous: full, incoming: partial, synced: false)
    #expect(merged.conversations.count == 51)
    #expect(merged.conversations.last == old)
    #expect(merged.next == "older")
  }

  @Test func overlappingSnapshotsCannotUndoANewerPin() async {
    let stale = row("pinned")
    var current = row("pinned", updated: 5)
    current.pinned = 2
    var another = row("another", updated: 5)
    another.pinned = 2
    let pages = [
      ConversationPage(conversations: [current, another], next: "more"),
      ConversationPage(conversations: [stale, row("chat")], next: nil)
    ]
    let (merged, _) = await ConversationListModel.merge(pages: pages, followed: ["pinned": stale])
    let sections = ConversationSections(merged)
    #expect(sections.pinned == [another, current])
    #expect(sections.recent == [row("chat")])
    let unpinned = row("pinned", updated: 6)
    let (newer, _) = await ConversationListModel.merge(pages: pages, followed: ["pinned": unpinned])
    #expect(ConversationSections(newer).pinned == [another])
    #expect(ConversationSections(newer).recent.first == unpinned)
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
