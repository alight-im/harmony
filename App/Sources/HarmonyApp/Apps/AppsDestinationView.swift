import HarmonyCore
import SwiftUI

/// Routes catalog actions through the stack that owns the Apps screen.
struct OpenAppsPage: Sendable {
  let open: @MainActor @Sendable (AppsDestination) -> Void
  @MainActor func callAsFunction(_ page: AppsDestination) { open(page) }
}

extension EnvironmentValues {
  @Entry var openAppsPage: OpenAppsPage? = nil
}

struct AppsLink<Label: View>: View {
  let destination: AppsDestination
  @ViewBuilder let label: Label
  @Environment(\.openAppsPage) private var open

  var body: some View {
    Button { open?(destination) } label: { label }
  }
}

/// The page for a pushed ``AppsDestination``.
struct AppsDestinationView: View {
  let destination: AppsDestination
  @Environment(\.openAppsPage) private var show
  @Environment(AppModel.self) private var app

  var body: some View {
    page
  }

  private func open(_ destination: AppsDestination) { show?(destination) }

  @ViewBuilder private var page: some View {
    switch destination {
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
      PluginListPage(title: "Installed", plugins: app.apps.installedPlugins)
    case .shelf(let shelf):
      PluginListPage(title: shelf.title, plugins: app.apps.plugins(on: shelf))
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
