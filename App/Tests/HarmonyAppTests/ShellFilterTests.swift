import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import Testing

@testable import HarmonyApp

@Suite struct ShellFilterTests {
  private func conversation(_ id: String, _ title: String, pinned: Int64? = nil, archived: Int64? = nil)
    -> ConversationRecord
  {
    ConversationRecord(
      owner: "o", conversation: id, title: title, pinned: pinned, archived: archived, created: 0,
      updated: 0)
  }

  @MainActor
  @Test func historyRetainsEveryRowWhenCachedPagesReplaceTheSelectedChat() {
    let rows = (0..<100).map { conversation(String($0), "Same title") }
    for count in [0, 1, 50, 100] {
      let loaded = Array(rows.prefix(count))
      let visible = SidebarHistory(loaded)
      #expect(Array(visible.opening) + Array(visible.older) == loaded)
      if count > 1 { #expect(visible.opening.count > 1) }
      if count == rows.count { #expect(!visible.older.isEmpty) }
    }
    let reordered = [rows[70]] + rows.filter { $0.id != rows[70].id }
    let updated = SidebarHistory(reordered)
    #expect(updated.opening.first == rows[70])
    #expect(Array(updated.opening) + Array(updated.older) == reordered)
  }

  @Test func searchKeepsMatchingTitlesInTheirSections() {
    let sections = ConversationSections([
      conversation("1", "Trip to Lisbon", pinned: 5),
      conversation("2", "Taxes"),
      conversation("3", "lisbon food", archived: 9),
    ])
    let filtered = SidebarFilter.apply(" LISBON ", to: sections)
    #expect(filtered.pinned.map(\.conversation) == ["1"])
    #expect(filtered.recent.isEmpty)
    #expect(filtered.archived.map(\.conversation) == ["3"])
    #expect(SidebarFilter.apply("  ", to: sections) == sections)
  }

  @Test func bannerSaysWhatTheConnectionIsDoing() {
    #expect(ConnectionStatus.make(for: .connected, isSynced: true) == nil)
    #expect(ConnectionStatus.make(for: .connected, isSynced: false)?.text == "Syncing…")
    #expect(ConnectionStatus.make(for: .connecting(attempt: 1), isSynced: false)?.text == "Connecting…")
    #expect(ConnectionStatus.make(for: .connecting(attempt: 3), isSynced: false)?.text == "Reconnecting…")
    #expect(
      ConnectionStatus.make(for: .waiting(attempt: 1, delay: .seconds(1), reason: "refused"), isSynced: true)?.text
        == "Offline: refused")
  }
}
