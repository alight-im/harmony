import HarmonyUI
import SwiftUI

/// A ring filled to `fraction`, orange from 90%.
struct ContextRing: View {
  let fraction: Double
  let lineWidth: CGFloat

  var body: some View {
    ZStack {
      Circle()
        .stroke(Color.harmonySurfaceForeground.opacity(0.18), lineWidth: lineWidth)
      Circle()
        .trim(from: 0, to: fraction)
        .stroke(
          fraction >= 0.9 ? Color.orange : Color.harmonySurfaceForeground,
          style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
    .animation(.snappy, value: fraction)
  }
}
