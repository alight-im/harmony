import SwiftUI

/// The open-sidebar mark every page shows: two rounded lines, the lower one
/// shorter, both flush left, scaled with the body text size.
///
/// It is an `Image` drawn in code rather than a stack of shapes: a toolbar's
/// glass button renders images like the symbols beside it, in full primary
/// color, but draws plain shapes in its dimmed vibrant style, which reads as
/// gray.
struct SidebarGlyph: View {
  @ScaledMetric(relativeTo: .body) private var width: CGFloat = 18
  @ScaledMetric(relativeTo: .body) private var shortWidth: CGFloat = 11
  @ScaledMetric(relativeTo: .body) private var thickness: CGFloat = 2
  @ScaledMetric(relativeTo: .body) private var gap: CGFloat = 5

  var body: some View {
    let height = thickness * 2 + gap
    let width = width, shortWidth = shortWidth, thickness = thickness, gap = gap
    Image(size: CGSize(width: width, height: height), label: Text("Open sidebar")) { context in
      let long = CGRect(x: 0, y: 0, width: width, height: thickness)
      let short = CGRect(x: 0, y: thickness + gap, width: shortWidth, height: thickness)
      context.fill(Capsule().path(in: long), with: .color(.black))
      context.fill(Capsule().path(in: short), with: .color(.black))
    }
    .renderingMode(.template)
    .foregroundStyle(Color.primary)
    .accessibilityHidden(true)
  }
}
