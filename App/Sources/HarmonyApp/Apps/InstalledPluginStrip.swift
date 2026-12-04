import AlightUIOutsiderUI
import SwiftUI

/// The installed plugins as a row of tiles: the first few, then a "+N" tile
/// for the rest that opens the full list.
struct InstalledPluginStrip: View {
  let plugins: [Plugin]
  let open: (AppsDestination) -> Void

  var body: some View {
    let shown = plugins.prefix(AppsStyle.stripLimit)
    let rest = plugins.count - shown.count
    HStack(spacing: AppsStyle.stripSpacing) {
      ForEach(shown) { plugin in
        InstalledPluginIcon(plugin: plugin, open: open)
      }
      if rest > 0 {
        Text("+\(rest)")
          .font(.system(size: 17, weight: .medium))
          .foregroundStyle(.primary)
          .frame(width: AppsStyle.rowIcon, height: AppsStyle.rowIcon)
          .alightSurface(.tinted(AppsStyle.tile), in: RoundedRectangle(cornerRadius: AppsStyle.rowIcon * 0.225, style: .continuous))
          .appsTapTarget("\(rest) more installed Apps") { open(.installedPlugins) }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct InstalledPluginIcon: View {
  @State private var source = UUID()
  @Environment(\.pluginIconZoom) private var zoom
  let plugin: Plugin
  let open: (AppsDestination) -> Void

  var body: some View {
    PluginIconView(icon: plugin.icon, size: AppsStyle.rowIcon)
      .pluginSource(source, in: zoom)
      .appsTapTarget(plugin.name) { open(.icon(plugin.id, source)) }
  }
}
