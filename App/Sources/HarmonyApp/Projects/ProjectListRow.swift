import HarmonyClient
import HarmonyCore
import SwiftUI

/// One project in the Projects list, with what Mail and Notes rows offer:
/// a long press for its menu (``ProjectMenuItems``), a swipe right to pin
/// it, and a swipe left to archive or delete it.
struct ProjectListRow: View {
  var project: ProjectRecord
  @Environment(AppModel.self) private var app
  @State private var prompt: ProjectPrompt?

  var body: some View {
    NavigationLink {
      ProjectDetailView(project: project)
    } label: {
      ProjectRowView(project: project)
    }
    .contextMenu {
      ProjectMenuItems(project: project, prompt: $prompt)
    }
    .swipeActions(edge: .leading) {
      Button(project.pinned == nil ? "Pin" : "Unpin", systemImage: project.pinned == nil ? "pin" : "pin.slash") {
        Task { await app.list.setPinned(project.pinned == nil, project) }
      }
      .tint(.primary)
    }
    .swipeActions(edge: .trailing) {
      // Red, but not `role: .destructive`: that role tells the List the
      // row is gone and animates it out at once, while this only asks; the
      // row count then disagrees with the data (an "invalid update"
      // exception) and the confirmation leaves with the row.
      Button("Delete", systemImage: "trash") { prompt = .delete }
        .tint(.red)
      Button(
        project.archived == nil ? "Archive" : "Unarchive",
        systemImage: project.archived == nil ? "archivebox" : "archivebox.fill"
      ) {
        Task { await app.list.update(project) { $0.archived = project.archived == nil } }
      }
      .tint(.primary)
    }
    .projectPrompts(for: project, prompt: $prompt)
  }
}
