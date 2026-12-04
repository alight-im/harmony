import AlightUIOutsiderUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// The models for background work: the fallback model and the background
/// model, saved in the account's preferences.
struct ModelSettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var edit: PreferenceEdit?

  private let serverDefaultKey = "__server_default__"

  var body: some View {
    let preferences = model.preferences
    let ready = preferences.isSynced || (preferences.preferences?.updated ?? 0) > 0
    let groups = SettingsModelOptions.groups(
      providers: model.catalog.providers,
      saved: [
        preferences.preferences?.titleModel, preferences.preferences?.fallbackModel,
        preferences.preferences?.backgroundModel,
      ])
    AlightSettingsPage {
      Section {
        Picker("Fallback model", selection: selection(preferences.preferences?.fallbackModel, groups) {
          edit = PreferenceEdit(.fallback($0))
        }) {
          Text("Server default").tag(serverDefaultKey)
          modelSections(groups)
        }
        .disabled(!ready)

        Picker("Background model", selection: selection(preferences.preferences?.backgroundModel, groups) {
          edit = PreferenceEdit(.backgroundModel($0))
        }) {
          Text("Fallback").tag(serverDefaultKey)
          modelSections(groups)
        }
        .disabled(!ready)
      } header: {
        Text("Models")
      } footer: {
        Text(
          ready
            ? "The fallback model is used when the background model isn't set. The background model runs all non-title background work — memory, summaries, backfill, and project state."
            : "Waiting to sync with the server.")
      }
    }
    .navigationTitle("Models")
    .task(id: edit) {
      guard let edit else { return }
      await edit.apply(to: model.preferences)
    }
  }

  /// The same model can come from several providers, so options are grouped
  /// under their provider instead of listed as look-alike names.
  @ViewBuilder
  private func modelSections(_ groups: [SettingsModelGroup]) -> some View {
    ForEach(groups) { group in
      Section(group.name) {
        ForEach(group.options) { option in
          Text(option.label).tag(option.id)
        }
      }
    }
  }

  private func selection(
    _ route: ModelRoute?, _ groups: [SettingsModelGroup], choose: @escaping (ModelRoute?) -> Void
  ) -> Binding<String> {
    Binding(
      get: { route.map(SettingsModelOptions.key) ?? serverDefaultKey },
      set: { choose($0 == serverDefaultKey ? nil : SettingsModelOptions.route(forKey: $0, in: groups)) }
    )
  }
}
