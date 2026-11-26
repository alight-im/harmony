import HarmonyClient
import HarmonyCore
import SwiftUI

/// What the person tells Harmony about how to reply and about themselves;
/// the instructions sync with the account.
struct PersonalizationSettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var draft: String?
  @State private var save: PreferenceEdit?
  @State private var saving = false
  @State private var note: String?

  var body: some View {
    let stored = model.preferences.preferences?.profile ?? ""
    let loaded = model.preferences.isSynced || model.preferences.preferences?.updated ?? 0 > 0
    let content = draft ?? stored
    SettingsPage {
      SettingsCard(title: "Instructions", footer: note ?? (loaded ? nil : "Waiting to sync with the server.")) {
        TextField(
          "How Harmony should reply, and what it should know about you.",
          text: Binding(get: { content }, set: { draft = $0 }), axis: .vertical
        )
        .lineLimit(5...)
        .disabled(!loaded || saving)
      }
    }
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        if saving {
          ProgressView()
        } else {
          Button("Save", systemImage: "checkmark", role: .confirm) {
            note = nil
            save = PreferenceEdit(.profile(content.trimmingCharacters(in: .whitespacesAndNewlines)))
          }
          .disabled(!loaded || content == stored)
        }
      }
    }
    .navigationTitle("Personalization")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .task(id: save) {
      guard let save else { return }
      saving = true
      await save.apply(to: model.preferences)
      saving = false
      draft = nil
      note = "Saved. Applies to new messages."
    }
  }
}
