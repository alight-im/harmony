import AlightUIOutsiderUI
import HarmonyCore
import SwiftUI

/// A login provider's official logo in a rounded square.
struct ProviderLoginMark: View {
  let provider: ModelLoginProvider

  var body: some View {
    mark
      .frame(width: 32, height: 32)
      .alightSurface(.tinted(Color.secondary.opacity(0.12)), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .accessibilityHidden(true)
  }

  @ViewBuilder private var mark: some View {
    if provider == .devin {
      // No Devin logo asset yet.
      Image(systemName: "terminal").font(.system(size: 16, weight: .semibold)).foregroundStyle(.secondary)
    } else {
      BrandLogo(name: BrandLogo.name(for: provider), size: 20)
    }
  }
}
