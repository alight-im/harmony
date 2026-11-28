import HarmonyUI
import SwiftUI

#if os(iOS)
  import UIKit

  /// Makes the window own the appearance: SwiftUI's preferred scheme does not
  /// reliably go back to the system one and leaves UIKit-hosted views and
  /// sheets behind.
  struct WindowStyleModifier: ViewModifier {
    let mode: ThemeMode

    func body(content: Content) -> some View {
      content
        .onAppear { apply(mode) }
        .onChange(of: mode) { _, mode in apply(mode) }
    }

    @MainActor
    private func apply(_ mode: ThemeMode) {
      let style: UIUserInterfaceStyle =
        switch mode {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
      for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        for window in scene.windows {
          window.overrideUserInterfaceStyle = style
          window.backgroundColor = UIColor(Color.harmonySystemBackground)
        }
      }
    }
  }
#endif
