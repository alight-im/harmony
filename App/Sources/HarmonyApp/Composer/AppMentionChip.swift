import HarmonyCore
import HarmonyClient
import AlightUIOutsiderUI
import SwiftUI

/// An App mentioned in the composer: its icon and name, inline before the
/// text as ChatGPT shows one, with no border or background. Backspace at
/// the start of the text takes it out. The message names it as `@Name`.
struct AppMentionChip: View {
  let app: Plugin
  let onRemove: () -> Void

  var body: some View {
    HStack(spacing: 4) {
      PluginIconView(icon: app.icon, size: 18)
      Text(app.name).font(.body.weight(.semibold))
    }
    .lineLimit(1)
    .fixedSize()
    .accessibilityElement(children: .combine)
    .accessibilityAction(named: "Remove \(app.name)", onRemove)
  }
}
