import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Three dots that rise in turn while the Bot is writing.
struct TypingIndicator: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
      let time = context.date.timeIntervalSinceReferenceDate
      HStack(spacing: 5) {
        ForEach(0..<3, id: \.self) { index in
          let phase = reduceMotion ? 0 : sin((time * 2 * .pi / 1.2) - Double(index) * 0.7)
          Circle()
            .fill(Color.primary.opacity(0.35 + 0.25 * max(0, phase)))
            .frame(width: 8, height: 8)
            .offset(y: -3 * max(0, phase))
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 14)
    .background(Color.primary.opacity(0.06), in: Capsule())
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement()
    .accessibilityLabel("Typing")
  }
}
