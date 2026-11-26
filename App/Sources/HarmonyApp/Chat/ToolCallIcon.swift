import HarmonyCore
import SwiftUI

/// A tool call's state drawn as a small line icon: spinner, check or cross.
struct ToolCallIcon: View {
  var status: ToolCallState

  var body: some View {
    GeometryReader { proxy in
      let size = min(proxy.size.width, proxy.size.height)
      let lineWidth = max(size * 0.09, 1)
      let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)

      switch status {
      case .running:
        ZStack {
          Circle()
            .trim(from: 0, to: 0.75)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
          Circle()
            .trim(from: 0.75, to: 1)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [2, 2]))
            .rotationEffect(.degrees(-90))
        }
      case .completed:
        Path { path in
          let checkSize = size * 0.28
          let startX = center.x - checkSize * 0.5
          let midX = center.x - checkSize * 0.1
          let endX = center.x + checkSize * 0.8
          let topY = center.y - checkSize * 0.3
          let midY = center.y + checkSize * 0.1
          let bottomY = center.y + checkSize * 0.5
          path.move(to: CGPoint(x: startX, y: midY))
          path.addLine(to: CGPoint(x: midX, y: bottomY))
          path.addLine(to: CGPoint(x: endX, y: topY))
        }
        .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
      case .failed:
        Path { path in
          let cross = size * 0.25
          path.move(to: CGPoint(x: center.x - cross, y: center.y - cross))
          path.addLine(to: CGPoint(x: center.x + cross, y: center.y + cross))
          path.move(to: CGPoint(x: center.x + cross, y: center.y - cross))
          path.addLine(to: CGPoint(x: center.x - cross, y: center.y + cross))
        }
        .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
      }
    }
  }
}
