import SwiftUI

struct PluginRow: View {
  let plugin: Plugin
  @Environment(AppModel.self) private var app

  var body: some View {
    NavigationLink {
      AppsDestinationView(destination: .plugin(plugin.id))
    } label: {
      Label {
        VStack(alignment: .leading) {
          Text(plugin.name)
          Text(plugin.tagline).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
        }
      } icon: {
        PluginIconView(icon: plugin.icon, size: 30)
      }
    }
    .contextMenu {
      if plugin.isInstalled && plugin.hasPlugin {
        NavigationLink {
          AppsDestinationView(destination: .pluginHSR(plugin.id))
        } label: { Label("HSR", systemImage: "curlybraces") }
      }
      actions
    }
    .swipeActions(allowsFullSwipe: false) { actions }
  }

  @ViewBuilder private var actions: some View {
    if !plugin.isInstalled {
      Button("Install", systemImage: "plus") { app.apps.install(plugin.id) }
    } else {
      if !plugin.isAlwaysEnabled {
        Button(plugin.isEnabled ? "Turn Off" : "Turn On", systemImage: plugin.isEnabled ? "pause.circle" : "play.circle") {
          app.apps.setEnabled(!plugin.isEnabled, for: plugin.id)
        }
      }
      if !plugin.isBuiltIn {
        Button("Uninstall", systemImage: "trash", role: .destructive) { app.apps.uninstall(plugin.id) }
      }
    }
  }
}
