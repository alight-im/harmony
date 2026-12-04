import AlightUIOutsiderUI
import SwiftUI

extension View {
  /// Blurs the transcript within the resting glass, below the editor and its controls.
  func composerGlass(radius: CGFloat, resting: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    return Group {
      if #available(iOS 26, macOS 26, *), Platform.isTouchDevice {
        glassEffect((resting ? Glass.clear : Glass.regular).interactive(), in: shape)
          .background {
            if resting {
              shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(Color.alightPage.opacity(0.35)) }
                .allowsHitTesting(false)
            }
          }
      } else {
        alightSurface(.glass(interactive: true), in: shape)
      }
    }
    #if os(iOS) && !targetEnvironment(macCatalyst)
    .background { ComposerGlassMarker(radius: radius).allowsHitTesting(false) }
    #endif
  }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
  import UIKit

  /// Reports the actual glass surface, including changes to its size while editing.
  private struct ComposerGlassMarker: UIViewRepresentable {
    let radius: CGFloat

    func makeUIView(context: Context) -> Marker { Marker() }

    func updateUIView(_ view: Marker, context: Context) {
      view.radius = radius
      view.setNeedsLayout()
    }

    final class Marker: UIView {
      var radius: CGFloat = 0

      override func layoutSubviews() {
        super.layoutSubviews()
        var parent = superview
        while let view = parent {
          if let dock = view as? any ComposerBackdropHosting {
            dock.setGlassMarker(self, radius: radius)
            return
          }
          parent = view.superview
        }
      }
    }
  }

  @MainActor protocol ComposerBackdropHosting: AnyObject {
    func setGlassMarker(_ marker: UIView, radius: CGFloat)
  }

  /// The dock owns the backdrop so its lower edge always reaches the viewport edge.
  final class ComposerEdgeBackdrop: UIView {
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private let tint = UIView()
    private let fade = CAGradientLayer()
    private let opening = CAShapeLayer()
    private let blurMask = UIView()
    private let blurFade = CAGradientLayer()

    init() {
      super.init(frame: .zero)
      isUserInteractionEnabled = false
      accessibilityElementsHidden = true
      addSubview(blur)
      addSubview(tint)
      tint.backgroundColor = UIColor(Color.alightPage)
      fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
      layer.mask = opening
      opening.fillRule = .evenOdd
      tint.layer.mask = fade
      blurMask.backgroundColor = .black
      blurFade.colors = fade.colors
      blurMask.layer.mask = blurFade
    }

    required init?(coder: NSCoder) { nil }

    func layout(glass: CGRect, radius: CGFloat, viewport: CGRect) {
      let start = glass.midY
      let end = glass.maxY + DockedComposerMetrics.tabBarSpacing
      frame = CGRect(x: viewport.minX, y: start, width: viewport.width, height: max(0, viewport.maxY - start))
      let hole = glass.offsetBy(dx: -frame.minX, dy: -frame.minY)
      let surface = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: hole)
      let outside = CGMutablePath()
      outside.addRect(bounds)
      outside.addPath(surface.cgPath)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      opening.frame = bounds
      opening.path = outside
      tint.frame = bounds
      fade.frame = bounds
      fade.locations = [0, NSNumber(value: Double(min(1, (end - start) / max(1, bounds.height))))]
      blur.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, end - start))
      // Ramp the material in with the same geometry as the page color.
      blurMask.frame = blur.bounds
      blurFade.frame = blurMask.bounds
      blur.mask = blurMask
      CATransaction.commit()
    }
  }
#endif
