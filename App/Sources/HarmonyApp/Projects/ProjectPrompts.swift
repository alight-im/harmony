import HarmonyClient
import HarmonyCore
import SwiftUI

/// Presents what ``ProjectMenuItems`` asks for: the rename alert and the
/// delete confirmation, then performs it.
struct ProjectPrompts: ViewModifier {
  var project: ProjectRecord
  @Binding var prompt: ProjectPrompt?
  @Environment(AppModel.self) private var app
  @State private var title = ""

  func body(content: Content) -> some View {
    content
      .alert("Rename Project", isPresented: isPresented(.rename)) {
        TextField("Project name", text: $title)
        Button("Cancel", role: .cancel) {}
        Button("Save") {
          let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !trimmed.isEmpty else { return }
          Task { await app.list.update(project) { $0.title = trimmed } }
        }
      }
      .confirmationDialog(
        "Delete “\(project.title)”?", isPresented: isPresented(.delete), titleVisibility: .visible
      ) {
        Button("Delete Project", role: .destructive) {
          Task { await app.list.delete(project) }
        }
      } message: {
        Text("Its chats, artifacts and pages stay, in no project.")
      }
      .onChange(of: prompt) { _, prompt in
        if prompt == .rename { title = project.title }
      }
  }

  private func isPresented(_ kind: ProjectPrompt) -> Binding<Bool> {
    Binding(
      get: { prompt == kind },
      set: { if !$0, prompt == kind { prompt = nil } }
    )
  }
}

extension View {
  /// Presents the prompts of a project's ``ProjectMenuItems``.
  func projectPrompts(for project: ProjectRecord, prompt: Binding<ProjectPrompt?>) -> some View {
    modifier(ProjectPrompts(project: project, prompt: prompt))
  }
}
