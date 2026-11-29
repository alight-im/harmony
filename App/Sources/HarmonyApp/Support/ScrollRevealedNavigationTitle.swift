import HarmonyCore
import HarmonyClient
import SwiftUI

extension View {
  /// Names a page whose own heading already shows `title` (an App's page,
  /// say) without showing it twice: the back button and its long-press menu
  /// read `title`, and the navigation bar shows it only once the heading has
  /// scrolled under the bar, as the App Store's app pages do.
  ///
  /// Apply it to the page's scroll view. `threshold` is how far the content
  /// scrolls before the heading is under the bar.
  func scrollRevealedNavigationTitle(_ title: String, threshold: CGFloat = 120) -> some View {
    modifier(ScrollRevealedNavigationTitle(title: title, threshold: threshold))
  }
}

private struct ScrollRevealedNavigationTitle: ViewModifier {
  let title: String
  let threshold: CGFloat
  @State private var isRevealed = false

  func body(content: Content) -> some View {
    content
      .onScrollGeometryChange(for: Bool.self) { geometry in
        geometry.contentOffset.y + geometry.contentInsets.top > threshold
      } action: { _, revealed in
        isRevealed = revealed
      }
      .navigationTitle(title)
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .principal) {
            Text(title)
              .font(.headline)
              .lineLimit(1)
              .opacity(isRevealed ? 1 : 0)
              .animation(.easeInOut(duration: 0.2), value: isRevealed)
              .accessibilityHidden(!isRevealed)
          }
        }
      #endif
  }
}
