import AlightUIOutsiderUI
import SwiftUI

extension View {
  /// Applies liquid glass to the composer surface.
  func composerGlass(radius: CGFloat, resting: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    return alightSurface(.glass(interactive: true), in: shape)
  }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
  import UIKit

  @MainActor protocol ComposerBackdropHosting: AnyObject {
    func setGlassMarker(_ marker: UIView, radius: CGFloat)
  }

  /// No-op placeholder — the bottom edge blur near the tab bar is disabled.
  final class ComposerEdgeBackdrop: UIView {
    init() {
      super.init(frame: .zero)
      isHidden = true
      isUserInteractionEnabled = false
      accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func layout(glass: CGRect, radius: CGFloat, viewport: CGRect) {
      isHidden = true
    }
  }
#endif
