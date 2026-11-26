import SwiftUI

/// A sidebar row's tap: it fires only for a tap that stays put, so a swipe
/// that starts on a row (closing the sidebar, say) never opens it. A Button
/// fires on any lift inside its frame, however far the finger travelled.
/// The row dims while it is held.
struct SidebarTapModifier: ViewModifier {
  var action: () -> Void
  @State private var isPressed = false

  func body(content: Content) -> some View {
    content
      .contentShape(Rectangle())
      .opacity(isPressed ? 0.55 : 1)
      .animation(.easeOut(duration: 0.12), value: isPressed)
      .onTapGesture(perform: action)
      // Only reports the press, for the dimming; never long enough to fire.
      .onLongPressGesture(minimumDuration: 60, maximumDistance: 8) {
      } onPressingChanged: { pressing in
        isPressed = pressing
      }
      .accessibilityAddTraits(.isButton)
      .accessibilityAction(.default) { action() }
  }
}

extension View {
  /// Runs `action` on a tap that stays put; see ``SidebarTapModifier``.
  func sidebarTap(_ action: @escaping () -> Void) -> some View {
    modifier(SidebarTapModifier(action: action))
  }
}
