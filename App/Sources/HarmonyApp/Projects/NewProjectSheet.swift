import HarmonyClient
import HarmonyUI
import SwiftUI

/// The form that creates a project: a title and a description the model reads
/// in every conversation of the project.
struct NewProjectSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppModel.self) private var app
  @State private var title = ""
  @State private var description = ""
  /// The project being created; `.task(id:)` below runs the save for it.
  @State private var creating: NewProject?

  var body: some View {
    NavigationStack {
      Form {
        TextField("Title", text: $title)
        TextField("Description", text: $description, axis: .vertical)
          .lineLimit(3...8)
      }
      .navigationTitle("New Project")
      .sheetPage()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Create") {
            creating = NewProject(title: title, description: description)
          }
          .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
    .task(id: creating) {
      guard let project = creating else { return }
      let description = project.description.trimmingCharacters(in: .whitespacesAndNewlines)
      await app.list.createProject(
        title: project.title.trimmingCharacters(in: .whitespacesAndNewlines),
        description: description.isEmpty ? nil : description)
      dismiss()
    }
  }

  /// What the form held when Create was tapped.
  private struct NewProject: Hashable {
    var title: String
    var description: String
  }
}
