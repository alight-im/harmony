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
  /// Attenuates the transcript behind the resting glass while keeping its controls crisp.
  func composerGlass(radius: CGFloat, resting: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    return Group {
      if #available(iOS 26, macOS 26, *), Platform.isTouchDevice {
        glassEffect((resting ? Glass.clear : Glass.regular).interactive(), in: shape)
          .background { shape.fill(Color.alightPage.opacity(resting ? 0.78 : 0)) }
      } else {
        alightSurface(.glass(interactive: true), in: shape)
      }
    }
    .anchorPreference(key: ComposerGlassBounds.self, value: .bounds) {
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
            let top = glass.midY
            let height = glass.height / 2 + (KeyboardVisibility.shared.isUp ? 10 : 120)
            let local = glass.offsetBy(dx: 0, dy: -top)
            let radius = min(preference.radius, local.height / 2)
            Rectangle().fill(.ultraThinMaterial)
              .overlay { Rectangle().fill(Color.alightPage.opacity(0.7)) }
              .mask {
                LinearGradient(colors: [.clear, .white, .white], startPoint: .top, endPoint: .bottom)
                  .mask {
                    Canvas { context, size in
                      var outsideGlass = Path(CGRect(origin: .zero, size: size))
                      outsideGlass.addPath(RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: local))
                      context.fill(outsideGlass, with: .color(.white), style: FillStyle(eoFill: true))
                    }
                  }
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
