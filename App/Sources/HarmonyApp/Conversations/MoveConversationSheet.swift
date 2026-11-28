import HarmonyCore
import HarmonyUI
import SwiftUI

/// Lists the projects a conversation can move to, and "No Project" to take it
/// out of the one it is in.
struct MoveConversationSheet: View {
  /// Every project.
  var projects: [ProjectRecord]
  /// The project the conversation is in now, or nil.
  var current: String?
  /// Called with the chosen project, or nil for none.
  var onMove: (String?) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      // A system list, so the sheet stays glass at the medium detent and
      // turns opaque at large on its own.
      List {
        row(title: "No Project", description: nil, project: nil)
        ForEach(projects) { project in
          row(title: project.title, description: project.description, project: project.project)
        }
      }
      .navigationTitle("Move to Project")
      .sheetPage()
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
  }

  private func row(title: String, description: String?, project: String?) -> some View {
    Button {
      onMove(project)
      dismiss()
    } label: {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .foregroundStyle(.primary)
          if let description, !description.isEmpty {
            Text(description)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
        Spacer()
        if project == current {
          Image(systemName: "checkmark")
            .foregroundStyle(.tint)
        }
      }
      .contentShape(Rectangle())
    }
    .tint(.primary)
  }
}
