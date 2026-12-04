import SwiftUI
import Foundation
#if os(iOS)
  import UIKit
#endif

/// The Chat Bot's rounded flower and the monochrome masks used in the tab strip.
struct Face: View {
  var template = false
  var filled = false

  #if os(iOS)
    static let outlineMask = tabMask(filled: false)
    static let filledMask = tabMask(filled: true)
    static let navigationIcon = Image(uiImage: outlineMask).renderingMode(.template)

    private static func tabMask(filled: Bool) -> UIImage {
      let renderer = ImageRenderer(content: Face(template: true, filled: filled))
      renderer.proposedSize = ProposedViewSize(width: 22, height: 22)
      renderer.scale = 3
      return renderer.uiImage ?? UIImage(systemName: filled ? "bubble.left.fill" : "bubble.left") ?? UIImage()
    }
  #else
    static let navigationIcon = Image(systemName: "bubble.left.fill")
  #endif

  var body: some View {
    GeometryReader { proxy in
      let side = min(proxy.size.width, proxy.size.height)
      ZStack {
        if template {
          if filled {
            Petals().fill(.primary)
          } else {
            Petals().stroke(.primary, lineWidth: side * 0.08).padding(side * 0.04)
          }
        } else {
          Petals().fill(RadialGradient(colors: [
            Color(red: 0.41, green: 0.97, blue: 1),
            Color(red: 0.03, green: 0.72, blue: 1),
            Color(red: 0, green: 0.49, blue: 0.95),
            Color(red: 0, green: 0.22, blue: 0.76)
          ], center: UnitPoint(x: 0.32, y: 0.14), startRadius: 0, endRadius: side * 0.94))
          Petals().stroke(.white.opacity(0.25), lineWidth: side * 0.018)
            .blur(radius: side * 0.02).offset(y: -side * 0.022)
          Ellipse().fill(.white.opacity(0.55)).frame(width: side * 0.2, height: side * 0.09)
            .rotationEffect(.degrees(-40)).blur(radius: side * 0.038)
            .offset(x: -side * 0.18, y: -side * 0.33)
        }
        HStack(spacing: side * 0.066) {
          ForEach(0..<2, id: \.self) { _ in
            Capsule()
              .fill(template ? Color.primary : Color(white: 0.11))
              .frame(width: side * (template ? 0.105 : 0.15), height: side * (template ? 0.23 : 0.28))
              .overlay(alignment: .top) {
                if !template {
                  Circle().fill(.white).frame(width: side * 0.062).padding(.top, side * 0.055)
                }
              }
          }
        }
        .offset(y: -side * 0.018)
        .blendMode(template && filled ? .destinationOut : .normal)
      }
      .frame(width: side, height: side)
      .compositingGroup()
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityHidden(true)
  }

  private struct Petals: Shape {
    func path(in rect: CGRect) -> Path {
      var path = Path()
      let step = Double.pi / 3
      func point(_ angle: Double, _ radius: CGFloat) -> CGPoint {
        CGPoint(x: rect.midX + cos(angle) * radius * rect.width,
                y: rect.midY + sin(angle) * radius * rect.height)
      }
      let start = -Double.pi / 2 - step * 0.76
      path.move(to: point(start, 0.42))
      for index in 0..<6 {
        let a = start + Double(index) * step
        path.addCurve(to: point(a + step, 0.42), control1: point(a + step * 0.21, 0.57),
                      control2: point(a + step * 0.79, 0.57))
      }
      path.closeSubpath()
      return path
    }
  }
}
