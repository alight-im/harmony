import SwiftUI

/// A deliberate right pull leaves vertical scrolling and timestamp drags alone.
struct ReplySwipe: ViewModifier {
  let enabled: Bool
  let action: () -> Void
  @GestureState private var translation: CGFloat = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .offset(x: reduceMotion ? 0 : translation)
      .overlay(alignment: .leading) {
        if translation > 0 {
          Image(systemName: "arrowshape.turn.up.left.fill")
            .font(.body.bold()).opacity(min(1, translation / 42))
            .padding(.leading, 7).accessibilityHidden(true)
        }
      }
      .simultaneousGesture(swipe, including: enabled ? .all : .subviews)
      .sensoryFeedback(.selection, trigger: translation >= 42) { _, crossed in crossed }
      .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: translation == 0)
  }

  private var swipe: some Gesture {
    DragGesture(minimumDistance: 16)
      .updating($translation) { drag, value, _ in
        let delta = drag.translation
        if enabled, delta.width > abs(delta.height) * 1.5 { value = min(delta.width, 55) }
      }
      .onEnded { drag in
        let delta = drag.translation
        if enabled, delta.width >= 42, delta.width > abs(delta.height) * 1.5 { action() }
      }
  }
}
