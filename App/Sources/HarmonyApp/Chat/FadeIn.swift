import SwiftUI

/// Fades new content in while a reply streams. Rows scrolled back into view
/// show at once: the list reuses rows, and fading them again looks broken.
///
/// The animation covers only this view's opacity; an animation keyed on the
/// reply's state would also move the rest of the reply through whatever layout
/// it passes on the way.
struct FadeIn: ViewModifier {
  @State private var shown: Bool

  /// - Parameter animated: Whether to fade; `false` shows the content at once.
  init(animated: Bool) {
    _shown = State(initialValue: !animated)
  }

  func body(content: Content) -> some View {
    content
      .opacity(shown ? 1 : 0)
      .onAppear { withAnimation(.smooth(duration: 0.3)) { shown = true } }
  }
}
