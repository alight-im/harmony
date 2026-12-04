import AlightUIOutsiderUI
import SwiftUI

/// Body text cut to a few lines, with a blue "More" at the end of the last
/// line that shows the rest.
struct ExpandableText: View {
  let text: String
  var lineLimit = 3
  @State private var expanded = false
  @State private var truncated = false

  var body: some View {
    Text(text)
      .font(AppsStyle.body)
      .foregroundStyle(.secondary)
      .lineSpacing(3)
      .lineLimit(expanded ? nil : lineLimit)
      .frame(maxWidth: .infinity, alignment: .leading)
      // Measured unseen over the text: it draws nothing and takes no touches.
      .overlay { measurement.allowsHitTesting(false) }
      .overlay(alignment: .bottomTrailing) {
        if truncated && !expanded {
          Button("More") { withAnimation(.snappy) { expanded = true } }
            .font(AppsStyle.body)
            .foregroundStyle(AppsStyle.link)
            .buttonStyle(.plain)
            .padding(.leading, 28)
            .alightSurface {
              LinearGradient(
                stops: [.init(color: AppsStyle.page.opacity(0), location: 0), .init(color: AppsStyle.page, location: 0.35)],
                startPoint: .leading, endPoint: .trailing)
            }
        }
      }
  }

  /// Lays the full text out unseen to learn whether the limit cuts it.
  private var measurement: some View {
    Text(text)
      .font(AppsStyle.body)
      .lineSpacing(3)
      .fixedSize(horizontal: false, vertical: true)
      .hidden()
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { full in
        truncated = full > AppsStyle.bodyLineHeight * CGFloat(lineLimit) + 1
      }
  }
}
