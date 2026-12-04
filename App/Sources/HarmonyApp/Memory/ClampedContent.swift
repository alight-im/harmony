import AlightUIOutsiderUI
import SwiftUI

/// Content cut to `limit` points tall when it runs longer, with a
/// "View more" button that shows it in full. The cut edge uses the system's
/// soft scroll-edge effect, the progressive blur iOS draws under bars.
///
/// It pads its content by `insets` itself, so a list row holding it sets
/// `.listRowInsets(EdgeInsets())` and the blur reaches the card's edges.
struct ClampedContent<Content: View>: View {
  enum MoreStyle {
    case glass
    case plain
  }

  var limit: CGFloat = 320
  var insets = EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
  var label = "View more"
  var style: MoreStyle = .glass
  var onMore: () -> Void
  @ViewBuilder var content: Content
  @State private var height: CGFloat = 0

  private var clamped: Bool { height > limit }

  @ViewBuilder
  var body: some View {
    switch style {
    case .glass:
      scrollContent
        .safeAreaBar(edge: .bottom) {
          if clamped {
            HStack {
              Spacer()
              Button(label, action: onMore)
                .font(.callout.weight(.medium))
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .alightSurface(.glass(interactive: true), in: Capsule())
            }
            .padding(.horizontal, insets.trailing - 6)
            .padding(.bottom, insets.bottom)
          }
        }
        .frame(height: height == 0 ? nil : min(height, limit))
    case .plain:
      VStack(alignment: .trailing, spacing: 0) {
        scrollContent
          .safeAreaBar(edge: .bottom) {
            if clamped {
              Color.clear.frame(height: 36).allowsHitTesting(false)
            }
          }
          .frame(height: height == 0 ? nil : min(height, limit))
        if clamped {
          Button(action: onMore) {
            Text(label)
              .font(.body.weight(.medium))
              .frame(minHeight: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .foregroundStyle(.primary)
          .padding(.horizontal, insets.trailing)
          .padding(.bottom, max(0, insets.bottom - 8))
        }
      }
    }
  }

  private var scrollContent: some View {
    ScrollView {
      content
        .padding(insets)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }
    .scrollDisabled(true)
    .scrollIndicators(.hidden)
    .scrollEdgeEffectStyle(.soft, for: .bottom)
  }
}
