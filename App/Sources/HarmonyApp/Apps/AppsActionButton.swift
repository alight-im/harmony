import HarmonyUI
import SwiftUI

/// The wide capsule button floating at the bottom of a plugin's page.
struct AppsActionButton: View {
  let title: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 17, weight: .medium))
        .foregroundStyle(Color.harmonyPrimaryButtonForeground)
        .frame(maxWidth: .infinity)
        .frame(height: AppsStyle.actionHeight)
        .background(Color.harmonyPrimaryButtonBackground, in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 20)
    .padding(.bottom, 8)
  }
}
