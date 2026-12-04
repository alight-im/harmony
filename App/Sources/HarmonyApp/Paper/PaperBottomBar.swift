import Foundation
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// The actions floating over Home and a page in a compact width (PAPER.md,
/// Home): a narrow **New page** capsule at the trailing edge, filled like
/// Claude's new-session button, and on a page an **Ask AI** glass capsule
/// before it. Search is the field at the top of Home, not a button here.
struct PaperBottomBar: View {
  /// Asks AI about the open page; nil on Home, which has no page to ask about.
  var onAskAI: (() -> Void)?
  let onNewPage: () -> Void

  var body: some View {
    GlassEffectContainer(spacing: 12) {
      HStack(spacing: 12) {
        Spacer(minLength: 0)
        if let onAskAI {
          Button(action: onAskAI) {
            Label("Ask AI", systemImage: "sparkles")
              .font(.body.weight(.semibold))
              .padding(.horizontal, 16)
              .frame(height: 44)
          }
          .buttonStyle(.plain)
          .foregroundStyle(.primary)
          .alightSurface(.glass(interactive: true), in: Capsule())
        }
        Button(action: onNewPage) {
          Label("New page", systemImage: "plus")
            .font(.body.weight(.semibold))
            // The primary fill's own lettering, as on every primary
            // button: the page's color, white in light and black in dark.
            .foregroundStyle(Color.alightOnPrimary)
            .padding(.horizontal, 6)
            .frame(height: 32)
        }
        // Filled with the label color, so it reads as the screen's one
        // primary action in light and dark.
        .buttonStyle(.glassProminent)
        .tint(Color.alightPrimaryFill)
        .keyboardShortcut("n", modifiers: [.command, .shift])
      }
    }
    .padding(.horizontal, 20)
    .padding(.bottom, 8)
    .frame(maxWidth: .infinity)
  }
}
