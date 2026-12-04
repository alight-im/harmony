import SwiftUI

/// Blend adjacent spreads of the same frozen page, using the two timing curves.
struct SidebarPageBlur: View {
  @Environment(\.colorScheme) private var colorScheme
  let page: SidebarBlurPyramid
  let frame: SidebarMotion.Frame
  let pageBackground: Color

  var body: some View {
    let left = 56 * frame.leadingBlur
    let right = (colorScheme == .dark ? 11 : 15) * frame.trailingBlur
    let span = max(0.001, left - right)
    let levels = page.levels
    // Shrink only the captured content. The feather masks must still cover
    // the full window, including the padded pixels beyond the page edge.
    let scale = CGSize(width: page.expansion.width * frame.pageScale,
                       height: page.expansion.height * frame.pageScale)
    ZStack {
      ForEach(levels.indices, id: \.self) { index in
        let level = levels[index]
        let previous = levels[max(0, index - 1)].radius
        let next = levels[min(index + 1, levels.count - 1)].radius
        if level.radius <= right && next > right {
          level.image.resizable()
            .scaleEffect(scale)
        } else if level.radius > right && previous < left {
          level.image.resizable()
            .scaleEffect(scale)
            .mask(feather(from: (left - level.radius) / span, to: (left - previous) / span))
        }
      }
    }
    .clipped()
    .background(pageBackground)
    .colorMultiply(colorScheme == .dark ? Color(white: frame.transmission) : .white)
    .overlay {
      if colorScheme == .dark {
        // The dark list lifts black to 26/255 at its leading edge and
        // falls back to the captured page at 60% of the window width.
        // Screen blends into the blur without darkening highlights.
        let lift = Color(.sRGB, white: 26.0 / 255)
        LinearGradient(
          colors: [lift, lift.opacity(0)],
          startPoint: .leading, endPoint: UnitPoint(x: 0.6, y: 0.5)
        )
        .blendMode(.screen)
        .opacity(frame.leadingBlur)
      }
    }
    // Fade the finished snapshot as one image so overlapping blur levels
    // don't obscure the live page a second time during the handoff.
    .compositingGroup()
    .opacity(frame.snapshotOpacity)
  }

  private func feather(from start: CGFloat, to end: CGFloat) -> LinearGradient {
    LinearGradient(colors: [.white, .white.opacity(0)], startPoint: UnitPoint(x: start, y: 0.5),
                   endPoint: UnitPoint(x: end, y: 0.5))
  }
}
