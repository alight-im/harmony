import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// A tappable card in the Bot thread that opens one of the actions the app
/// or the Bot offers, such as customizing the Bot.
struct BotActionCard: View {
  let title: String
  let systemImage: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: systemImage)
        Text(title)
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
      }
      .font(.body.weight(.medium))
      .foregroundStyle(Color.accentColor)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
