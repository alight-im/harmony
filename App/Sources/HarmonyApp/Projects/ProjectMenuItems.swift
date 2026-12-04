import HarmonyClient
import HarmonyCore
import SwiftUI

/// Every action on one project, for its context menu: pin, rename, archive
/// and delete. Pin and archive act at once; rename and delete set `prompt`,
/// which ``ProjectPrompts`` presents.
struct ProjectMenuItems: View {
  var project: ProjectRecord
  @Binding var prompt: ProjectPrompt?
  @Environment(AppModel.self) private var app

  var body: some View {
    Button(project.pinned == nil ? "Pin" : "Unpin", systemImage: project.pinned == nil ? "pin" : "pin.slash") {
      Task { await app.list.setPinned(project.pinned == nil, project) }
    }
    Button("Rename", systemImage: "pencil") { prompt = .rename }
    Divider()
    Button(
      project.archived == nil ? "Archive" : "Unarchive",
      systemImage: project.archived == nil ? "archivebox" : "archivebox.fill"
    ) {
      Task { await app.list.update(project) { $0.archived = project.archived == nil } }
    }
    Button("Delete", systemImage: "trash", role: .destructive) { prompt = .delete }
      .tint(.red)
  }
}
