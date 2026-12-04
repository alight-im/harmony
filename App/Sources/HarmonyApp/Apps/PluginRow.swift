import SwiftUI

/// A plugin in a list: icon, name and tagline, then "•••" with its actions,
/// or "+" to install it when it is not installed.
struct PluginRow: View {
  @State private var source = UUID()
  @Environment(\.pluginIconZoom) private var zoom
  let plugin: Plugin
  let open: (AppsDestination) -> Void
  @Environment(AppModel.self) private var app

  var body: some View {
    HStack(spacing: 16) {
      HStack(spacing: 16) {
        PluginIconView(icon: plugin.icon, size: AppsStyle.rowIcon).pluginSource(source, in: zoom)
        VStack(alignment: .leading, spacing: 3) {
          Text(plugin.name)
            .font(AppsStyle.rowTitle)
            .foregroundStyle(.primary)
          Text(plugin.tagline)
            .font(AppsStyle.rowDetail)
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .appsTapTarget(plugin.name) { open(.icon(plugin.id, source)) }
      trailing
    }
    .frame(minHeight: AppsStyle.rowPitch)
  }

  @ViewBuilder
  private var trailing: some View {
    if plugin.isInstalled {
      Menu {
        Button("Details", systemImage: "info.circle") { open(.plugin(plugin.id)) }
        if plugin.hasPlugin {
          Button("HSR", systemImage: "curlybraces") { open(.pluginHSR(plugin.id)) }
        }
        if plugin.isAlwaysEnabled {
          EmptyView()
        } else if plugin.isEnabled {
          Button("Turn off", systemImage: "pause.circle") { app.apps.setEnabled(false, for: plugin.id) }
        } else {
          Button("Turn on", systemImage: "play.circle") { app.apps.setEnabled(true, for: plugin.id) }
        }
        if !plugin.isBuiltIn {
          Divider()
          Button("Uninstall", systemImage: "trash", role: .destructive) { app.apps.uninstall(plugin.id) }
        }
      } label: {
        Image(systemName: "ellipsis")
          .font(.system(size: 17, weight: .bold))
          .foregroundStyle(.secondary)
          .frame(width: 36, height: 44)
          .contentShape(Rectangle())
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .accessibilityLabel("\(plugin.name) actions")
    } else {
      Button { app.apps.install(plugin.id) } label: {
        Image(systemName: "plus")
          .font(.system(size: 22, weight: .regular))
          .foregroundStyle(.secondary)
          .frame(width: 36, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Install \(plugin.name)")
    }
  }
}
