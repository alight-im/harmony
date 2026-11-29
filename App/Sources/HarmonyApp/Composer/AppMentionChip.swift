import HarmonyCore
import HarmonyClient
import HarmonyUI
import SwiftUI

/// An App mentioned in the composer: its icon and name in a capsule, with a
/// button that takes the mention out. The message names it as `@Name`.
struct AppMentionChip: View {
  let app: Plugin
  let onRemove: () -> Void

  var body: some View {
    HStack(spacing: 6) {
      PluginIconView(icon: app.icon, size: 20)
      Text(app.name).font(.subheadline.weight(.semibold))
      Button(action: onRemove) {
        Image(systemName: "xmark")
          .font(.caption2.weight(.bold))
          .foregroundStyle(.secondary)
          .frame(width: 20, height: 20)
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Remove \(app.name)")
    }
    .padding(.leading, 4)
    .padding(.trailing, 6)
    .padding(.vertical, 4)
    .background(Color.harmonySurface, in: Capsule())
  }
}
