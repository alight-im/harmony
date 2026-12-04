import AlightUIOutsiderUI
import SwiftUI

private struct ComposerGlassBounds: PreferenceKey {
  struct Glass {
    let bounds: Anchor<CGRect>
    let radius: CGFloat
  }

  static var defaultValue: Glass? { nil }
  static func reduce(value: inout Glass?, nextValue: () -> Glass?) {
    if let next = nextValue() { value = next }
  }
}

extension View {
  func reportComposerGlass(radius: CGFloat) -> some View {
    anchorPreference(key: ComposerGlassBounds.self, value: .bounds) {
      ComposerGlassBounds.Glass(bounds: $0, radius: radius)
    }
  }

  /// Fades scrolling text through native material while leaving the composer glass clear.
  @ViewBuilder func composerEdgeBackdrop() -> some View {
    if Platform.isTouchDevice {
      backgroundPreferenceValue(ComposerGlassBounds.self) { preference in
        GeometryReader { proxy in
          if let preference {
            let glass = proxy[preference.bounds]
            let top = glass.minY - 24
            let height = glass.height + 24 + (KeyboardVisibility.shared.isUp ? 10 : 120)
            let local = glass.offsetBy(dx: 0, dy: -top)
            let radius = min(preference.radius, local.height / 2)
            Rectangle().fill(.ultraThinMaterial)
              .overlay { Rectangle().fill(Color.alightPage.opacity(0.7)) }
              .mask {
                LinearGradient(colors: [.clear, .white, .white], startPoint: .top, endPoint: .bottom)
                  .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                      .frame(width: local.width, height: local.height)
                      .position(x: local.midX, y: local.midY)
                      .blendMode(.destinationOut)
                  }
                  .compositingGroup()
              }
              .frame(width: proxy.size.width, height: height)
              .offset(y: top)
          }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
    } else {
      self
    }
  }
}
