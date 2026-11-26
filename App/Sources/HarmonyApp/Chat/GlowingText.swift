import SwiftUI

/// Dimmed text with a highlight sweeping across it while the reply is in progress.
struct GlowingText: View {
  var text: String

  var body: some View {
    TimelineView(.animation) { context in
      let period = 1.8
      let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
      Text(text)
        .foregroundStyle(.tertiary)
        .overlay {
          GeometryReader { proxy in
            let band = max(proxy.size.width * 0.5, 40)
            LinearGradient(colors: [.clear, .primary, .clear], startPoint: .leading, endPoint: .trailing)
              .frame(width: band)
              .offset(x: -band + (proxy.size.width + band) * phase)
          }
          .mask { Text(text) }
        }
        .shadow(color: .primary.opacity(0.25), radius: 6)
    }
  }
}
