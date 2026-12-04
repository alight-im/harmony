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
        PluginIconView(icon: plugin.icon, size: AppsStyle.rowIcon)
          .appsTapTarget(plugin.name) { open(.plugin(plugin.id)) }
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
