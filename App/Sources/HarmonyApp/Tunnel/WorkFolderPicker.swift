import HarmonyClient
import HarmonyUI
import SwiftUI
import UniformTypeIdentifiers

/// Adds a folder for Work chats on a computer: by its path, or, for this Mac,
/// by choosing it.
struct WorkFolderPicker: View {
  /// The tunnel device the folder is on; nil is the server.
  let device: String?
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var path = ""
  @State private var isChoosing = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Path, such as ~/Developer/project", text: $path)
            .autocorrectionDisabled()
          #if os(macOS)
            if device != nil, device == TunnelSetup.localDevice {
              Button("Choose on This Mac…") { isChoosing = true }
            }
          #endif
        } footer: {
          Text("The folder's full path on the computer.")
        }
      }
      .formStyle(.grouped)
      .navigationTitle("Add Folder")
      .sheetPage()
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add") { Task { await add() } }
            .disabled(path.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
      .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { result in
        if case .success(let url) = result { path = url.path(percentEncoded: false) }
      }
    }
  }

  private func add() async {
    let chosen = path.trimmingCharacters(in: .whitespaces)
    guard await app.workFolders.add(path: chosen, device: device) != nil else { return }
    app.workFolder = chosen
    dismiss()
  }
}
