import AlightUIOutsiderUI
import SwiftUI

/// A person's message, with long text softly clamped until it is expanded.
struct UserMessageText: View {
  var id: String
  var text: String
  var padding: CGFloat
  var fullyExpanded = false
  /// The text colour on a coloured bubble, such as the Bot thread's blue;
  /// nil for the usual black or white bubble.
  var onColor: Color? = nil

  @Environment(\.colorScheme) private var colorScheme
  private static let collapsedHeight: CGFloat = 240
  @State private var textHeight: CGFloat = 0
  @State private var expanded = false

  var body: some View {
    Group {
      if !fullyExpanded && !expanded && textHeight > Self.collapsedHeight {
        ClampedContent(
          limit: Self.collapsedHeight + 2 * padding,
          insets: EdgeInsets(top: padding, leading: padding, bottom: padding, trailing: padding),
          label: "Show more", style: .plain,
          onMore: { withAnimation(.easeInOut(duration: 0.2)) { expanded = true } }
        ) {
          content
        }
        .overlay {
          // Keep measuring while clamped: an early narrow layout must not
          // leave a short message stuck at the collapsed height.
          measuredContent
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hidden()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      } else {
        measuredContent.padding(padding)
      }
    }
    .onChange(of: id) { _, _ in expanded = false }
    .onChange(of: text) { _, _ in expanded = false }
  }

  private var measuredContent: some View {
    content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
  }

  private var content: some View {
    Text(verbatim: text.isEmpty ? " " : text)
      .font(.system(size: ChatTypography.bodySize))
      .lineSpacing(ChatTypography.lineSpacing)
      .foregroundStyle(onColor ?? (colorScheme == .dark ? Color.black : Color.white))
      .fixedSize(horizontal: false, vertical: true)
  }
}
