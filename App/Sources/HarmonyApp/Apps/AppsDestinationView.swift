import HarmonyCore
import SwiftUI

/// The page for a pushed ``AppsDestination``.
struct AppsDestinationView: View {
  @Environment(\.pluginIconZoom) private var iconZoom
  let destination: AppsDestination
  let open: (AppsDestination) -> Void
  @Environment(AppModel.self) private var app

  var body: some View {
    switch destination {
    case .icon(let id, let source):
      if let plugin = app.apps.plugin(id), let iconZoom {
        PluginDetailView(plugin: plugin, open: open)
          .navigationTransition(.zoom(sourceID: source, in: iconZoom))
      } else if let plugin = app.apps.plugin(id) {
        PluginDetailView(plugin: plugin, open: open)
      } else { unavailable }
    case .plugin(let id):
      if let plugin = app.apps.plugin(id) {
        PluginDetailView(plugin: plugin, open: open)
      } else {
        unavailable
      }
    case .pluginHSR(let id):
      if let plugin = app.apps.plugin(id) {
        PluginHSRView(plugin: plugin, open: open)
      } else {
        unavailable
      }
    case .pluginFunctions(let id):
      if let plugin = app.apps.plugin(id) {
        PluginFunctionsView(plugin: plugin, open: open)
      } else {
        unavailable
      }
    case .pluginFunction(let id, let name):
      if let function = app.apps.plugin(id)?.functions.first(where: { $0.name == name }) {
        PluginFunctionView(function: function)
      } else {
        unavailable
      }
    case .pluginGroup(let id, let group):
      if let plugin = app.apps.plugin(id), let found = plugin.groups.first(where: { $0.name == group }) {
        PluginGroupFunctionsView(plugin: plugin, group: found, open: open)
      } else {
        unavailable
      }
    case .pluginGroupFunction(let function):
      PluginFunctionView(function: function)
    case .installedPlugins:
      PluginListPage(title: "Installed", plugins: app.apps.installedPlugins, open: open)
    case .shelf(let shelf):
      PluginListPage(title: shelf.title, plugins: app.apps.plugins(on: shelf), open: open)
    case .installedSkills:
      SkillListPage(title: "Installed", skills: app.apps.installedSkills)
    case .wasmApp(let id):
      if let plugin = app.apps.plugin(id), plugin.hasUI {
        WasmAppScreen(appID: plugin.id, name: plugin.name)
      } else {
        unavailable
      }
    case .cairnRepositories:
      CairnRepositoriesView()
    }
  }

  private var unavailable: some View {
    ContentUnavailableView("App unavailable", systemImage: "shippingbox")
  }
}
