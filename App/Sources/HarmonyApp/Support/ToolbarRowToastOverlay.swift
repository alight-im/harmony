import HarmonyUI
import SwiftUI

extension View {
  /// Shows the environment's ``ToastCenter`` messages over this view as
  /// Harmony's toasts: a closable ``ToastBanner`` on the toolbar's button
  /// row that a swipe up puts away, gone on its own after
  /// ``ToolbarRowToastOverlay/displayDuration``.
  func toolbarRowToastOverlay() -> some View {
    modifier(ToolbarRowToastOverlay())
  }
}

/// Draws the ``ToastCenter``'s message over the content and dismisses it
/// after ``displayDuration``, from its own `.task`.
private struct ToolbarRowToastOverlay: ViewModifier {
  /// How long a message stays on screen unless closed or swiped away.
  static let displayDuration = Duration.seconds(3)

  @Environment(ToastCenter.self) private var toastCenter

  func body(content: Content) -> some View {
    content
      .overlay(alignment: .top) {
        if let message = toastCenter.message {
          ToastBanner(text: message) { toastCenter.dismiss() }
            .toastRowPlacement()
            .transition(.move(edge: .top).combined(with: .opacity))
            // Swiping it up puts it away, as a system banner.
            .gesture(
              DragGesture(minimumDistance: 8).onEnded { value in
                if value.translation.height < -12 { toastCenter.dismiss() }
              })
        }
      }
      .animation(.harmonySpring, value: toastCenter.message)
      .task(id: toastCenter.message) {
        guard toastCenter.message != nil else { return }
        if await Task.sleepUnlessCancelled(for: Self.displayDuration) { toastCenter.dismiss() }
      }
  }
}
