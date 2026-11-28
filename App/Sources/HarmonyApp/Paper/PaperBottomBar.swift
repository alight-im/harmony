import Foundation
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The glass bar floating over Home and a page (PAPER.md, Home): search,
/// Ask AI and a new page.
struct PaperBottomBar: View {
  let onSearch: () -> Void
  let onAskAI: () -> Void
  let onNewPage: () -> Void

  var body: some View {
    GlassEffectContainer(spacing: 12) {
      HStack(spacing: 12) {
        Button(action: onSearch) {
          Image(systemName: "magnifyingglass")
            .font(.title3.weight(.medium))
            .frame(width: 48, height: 48)
        }
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel("Search pages")

        Button(action: onAskAI) {
          Label("Ask AI", systemImage: "sparkles")
            .font(.body.weight(.semibold))
            .padding(.horizontal, 22)
            .frame(height: 48)
        }
        .glassEffect(.regular.interactive(), in: Capsule())

        Button(action: onNewPage) {
          Image(systemName: "square.and.pencil")
            .font(.title3.weight(.medium))
            .frame(width: 48, height: 48)
        }
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel("New page")
        .keyboardShortcut("n", modifiers: [.command, .shift])
      }
      .buttonStyle(.plain)
      .foregroundStyle(.primary)
    }
    .padding(.bottom, 8)
    .frame(maxWidth: .infinity)
  }
}
