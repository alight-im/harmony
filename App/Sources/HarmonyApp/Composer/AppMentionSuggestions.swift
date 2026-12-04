import HarmonyCore
import HarmonyClient
import AlightUIOutsiderUI
import SwiftUI

/// The Apps matching an `@` being typed, listed over the composer as
/// ChatGPT lists its apps: each with its icon, name and tagline. Picking one
/// turns the `@` word into the App's chip (``AppMentionChip``).
struct AppMentionSuggestions: View {
  let apps: [Plugin]
  let onPick: (Plugin) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(apps) { app in
        Button { onPick(app) } label: {
          HStack(spacing: 12) {
            PluginIconView(icon: app.icon, size: 30)
            VStack(alignment: .leading, spacing: 1) {
              Text(app.name).font(.body.weight(.medium))
              Text(app.tagline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mention \(app.name)")
      }
    }
    .padding(.vertical, 6)
    .alightSurface(.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
  }
}
