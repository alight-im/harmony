import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Only subscribes to the archive page the person is reading.
struct ArchivePage: View {
  @Environment(BrowserStore.self) private var browser
  @State private var entries: [AppDataRecord] = []
  @State private var cursors: [String] = []
  @State private var restoring: String?
  @State private var loading = true

  var body: some View {
    List {
      Section("Archive") {
        Picker("Archive inactive tabs", selection: Binding(
          get: { browser.library.retention },
          set: { browser.save(.retention($0)) }
        )) {
          ForEach(BrowserEntry.Retention.allCases, id: \.self) { policy in
            Text(label(policy)).tag(policy)
          }
        }
        if loading { ProgressView() }
        else if entries.isEmpty { Text("No archived tabs").foregroundStyle(.secondary) }
        ForEach(entries) { row in
          ArchiveRow(row: row) { restoring = row.dataKey }
        }
        HStack {
          Button("Newer") { cursors.removeLast() }.disabled(cursors.isEmpty)
          Spacer()
          Button("Older") { if let last = entries.last { cursors.append(last.dataKey) } }
            .disabled(entries.count < 50)
        }.buttonStyle(.borderless)
      }
    }
    .task(id: cursors.last) {
      loading = true
      entries = []
      do {
        for try await snapshot in browser.connection.browserArchive(after: cursors.last) {
          try Task.checkCancellation()
          entries = snapshot.value
          loading = false
        }
      } catch { browser.report(error) }
    }
    .task(id: restoring) {
      guard let restoring else { return }
      defer { self.restoring = nil }
      do {
        if try await browser.connection.changeBrowser(.restore(key: restoring, at: browser.minter.now())) == false {
          browser.failure = "This tab is no longer in the archive."
        }
      } catch { browser.report(error) }
    }
  }

  private func label(_ policy: BrowserEntry.Retention) -> String {
    switch policy {
    case .never: "Never"
    case .halfDay: "12 hours"
    case .day: "1 day"
    case .week: "7 days"
    case .month: "30 days"
    }
  }
}

private struct ArchiveRow: View {
  let row: AppDataRecord
  let restore: () -> Void
  @Environment(BrowserStore.self) private var browser
  @State private var tab: BrowserEntry.Tab?

  var body: some View {
    HStack {
      if let tab {
        VStack(alignment: .leading) {
          Text(tab.title)
          Text(tab.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        Button("Restore", action: restore).buttonStyle(.borderless)
      }
    }
    .task(id: row.updated) {
      do {
        if case .tab(let value) = try BrowserEntry(row: row) { tab = value }
      } catch { browser.report(error) }
    }
  }
}
