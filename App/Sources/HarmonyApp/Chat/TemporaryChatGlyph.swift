import SwiftUI

/// The temporary-chat button's icon: a dashed speech bubble, with a check
/// inside while temporary chats are on.
struct TemporaryChatGlyph: View {
  var isOn: Bool

  var body: some View {
    ZStack {
      DashedBubbleShape()
        .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round, dash: [3.2, 3.2]))
      if isOn {
        Image(systemName: "checkmark")
          .font(.system(size: 10, weight: .bold))
          .offset(y: -1)
      }
    }
    .frame(width: 22, height: 22)
  }
}

/// A round speech bubble with its tail at the bottom left.
private struct DashedBubbleShape: Shape {
  func path(in rect: CGRect) -> Path {
    let radius = min(rect.width, rect.height) / 2 - 1
    let center = CGPoint(x: rect.midX, y: rect.midY - 1)
    var path = Path()
    // From the tail's upper side, round the circle clockwise to its lower side.
    path.addRelativeArc(center: center, radius: radius, startAngle: .degrees(150), delta: .degrees(330))
    path.addLine(to: CGPoint(x: rect.minX + 1, y: rect.maxY - 0.5))
    path.closeSubpath()
    return path
  }
}
