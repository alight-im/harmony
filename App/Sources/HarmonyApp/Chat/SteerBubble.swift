import HarmonyUI
import SwiftUI

/// A message the person sent into a running reply: their bubble, where the
/// model read it, or after the reply while it waits to be read
/// (docs/DATA.md, Steering).
struct SteerBubble: View {
  var text: String
  /// Whether the reply has not read it yet.
  var isWaiting = false
  /// Whether it goes in at once rather than at the reply's next step.
  var interrupts = true

  var body: some View {
    VStack(alignment: .trailing, spacing: 4) {
      HStack {
        Spacer(minLength: 28)
        Text(verbatim: text)
          .font(.system(size: ChatTypography.bodySize))
          .lineSpacing(ChatTypography.lineSpacing)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 14)
          .padding(.vertical, 10)
          .background(Color.harmonyBubble, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
          .opacity(isWaiting ? 0.6 : 1)
          .textSelection(.enabled)
      }
      if isWaiting {
        Text(interrupts ? "Sending" : "Sends after this step")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
  }
}
