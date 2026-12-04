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
