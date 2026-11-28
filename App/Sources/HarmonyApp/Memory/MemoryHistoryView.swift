import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The trail of changes made to the memory profile and its pages, newest first.
/// Replaces the dated changelog Harmony used to keep inside the profile itself.
struct MemoryHistoryView: View {
  let model: MemoryModel
  @State private var opened: MemoryHistoryRecord?

  var body: some View {
    Form {
      if model.failure != nil {
        Section {
          Text("Couldn't load the edit history.").font(.harmonyDetail).foregroundStyle(.red)
          Button("Retry") { model.dismissFailure() }
        }
      }
      // The app keeps the history synced, so there is nothing to wait for:
      // the list shows as it is, and "no edits" only once the server agrees.
      if model.history.isEmpty {
        if model.isSynced {
          Section {
            Text("No edits recorded yet.")
              .font(.harmonyValue)
              .foregroundStyle(.secondary)
          }
        }
      } else {
        Section {
          ForEach(model.history, id: \.entry) { entry in
            Button { opened = entry } label: {
              MemoryHistoryRow(entry: entry)
            }
            .tint(.primary)
          }
        }
      }
    }
    .sheet(item: $opened) { entry in
      MemoryHistoryDetailSheet(entry: entry)
    }
    .navigationTitle("Edit history")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}

/// One change, as a plain system row: what changed, what was done, when.
/// Tapping it opens the full change; separators are the list's own.
private struct MemoryHistoryRow: View {
  let entry: MemoryHistoryRecord

  private var isPage: Bool { entry.kind == "page" }

  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: 3) {
        Text(isPage ? (entry.title ?? "Page") : "Profile")
          .fontWeight(.medium)
        Text(entry.detail)
          .font(.subheadline)
          .foregroundStyle(.secondary)
        Text(formatWhen(entry.at))
          .font(.footnote)
          .foregroundStyle(.tertiary)
      }
    } icon: {
      Image(systemName: isPage ? "doc.text" : "person.text.rectangle")
        .foregroundStyle(.secondary)
    }
    .padding(.vertical, 2)
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
  }
}
