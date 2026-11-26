import HarmonyCore
import SwiftUI

/// A login provider's official logo in a rounded square.
struct ProviderLoginMark: View {
  let provider: ModelLoginProvider

  var body: some View {
    BrandLogo(name: BrandLogo.name(for: provider), size: 20)
      .frame(width: 32, height: 32)
      .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .accessibilityHidden(true)
  }
}
