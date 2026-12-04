import SwiftUI

struct PluginRow: View {
  let plugin: Plugin
  @Environment(AppModel.self) private var app

  var body: some View {
    HStack(spacing: 12) {
      NavigationLink {
        AppsDestinationView(destination: .plugin(plugin.id))
      } label: {
        HStack(spacing: 14) {
          PluginIconView(icon: plugin.icon, size: AppsStyle.rowIcon)
          VStack(alignment: .leading, spacing: 3) {
            Text(plugin.name).font(.body)
            Text(plugin.tagline).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 72)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if plugin.isInstalled {
        Menu {
          NavigationLink {
            AppsDestinationView(destination: .plugin(plugin.id))
          } label: { Label("Details", systemImage: "info.circle") }
          if plugin.hasPlugin {
            NavigationLink {
              AppsDestinationView(destination: .pluginHSR(plugin.id))
            } label: { Label("HSR", systemImage: "curlybraces") }
          }
          actions
        } label: {
          Image(systemName: "ellipsis").font(.headline)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("\(plugin.name) actions")
      } else {
        Button { app.apps.install(plugin.id) } label: {
          Image(systemName: "plus").font(.title2)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Install \(plugin.name)")
      }
    }
    .buttonStyle(.plain)
    .contextMenu { actions }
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
          .tint(.red)
      }
    }
  }
}
