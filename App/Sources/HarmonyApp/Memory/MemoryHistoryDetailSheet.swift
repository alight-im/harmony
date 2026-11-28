import HarmonyCore
import HarmonyUI
import SwiftUI

/// One memory edit in full, laid out like a tool call: what it touched, the
/// description, what changed and why.
struct MemoryHistoryDetailSheet: View {
  let entry: MemoryHistoryRecord
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      // A system list, so the sheet stays glass at the medium detent and
      // turns opaque at large on its own.
      List {
        // The date is the last section's footer, right under it.
        let sections = self.sections
        ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
          ToolCallSection(
            title: section.title, text: section.text,
            footer: index == sections.count - 1 ? formatWhen(entry.at) : nil)
        }
      }
      .navigationTitle(entry.kind == "page" ? "Page edit" : "Profile edit")
      .sheetPage()
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
  }

  /// The parts the edit has, in order: the page it touched, the
  /// description, what changed and why.
  private var sections: [(title: String, text: String)] {
    var sections: [(title: String, text: String)] = []
    if let title = entry.title, !title.isEmpty { sections.append(("Page", title)) }
    sections.append(("Description", entry.detail))
    if let changes = entry.changes, !changes.isEmpty { sections.append(("Changes", changes)) }
    if let reason = entry.reason, !reason.isEmpty { sections.append(("Reason", reason)) }
    return sections
  }
}
