import SwiftUI

/// A short message shown at the top of the window, for example "Copied".
///
/// ``ToastOverlayModifier`` clears the message after a moment from its own
/// `.task`, so nothing here keeps a task.
@MainActor
@Observable
final class ToastCenter {
  /// The message on screen, or `nil`.
  private(set) var message: String?

  /// Shows `text`, replacing any message on screen.
  func show(_ text: String) {
    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { message = text }
  }

  /// Hides the message.
  func dismiss() {
    withAnimation(.easeOut(duration: 0.22)) { message = nil }
  }
}

/// Draws the ``ToastCenter``'s message over the content and dismisses it after 1.6 seconds.
struct ToastOverlayModifier: ViewModifier {
  @Environment(ToastCenter.self) private var toastCenter

  func body(content: Content) -> some View {
    content
      .overlay(alignment: .top) {
        if let message = toastCenter.message {
          ToastView(message: message)
            .padding(.top, 12)
            .transition(.move(edge: .top).combined(with: .opacity))
            .allowsHitTesting(false)
        }
      }
      .animation(.spring(response: 0.32, dampingFraction: 0.86), value: toastCenter.message)
      .task(id: toastCenter.message) {
        guard toastCenter.message != nil else { return }
        await Task.sleepUnlessCancelled(for: .seconds(1.6))
        if !Task.isCancelled { toastCenter.dismiss() }
      }
  }
}

extension View {
  /// Shows the ``ToastCenter``'s messages over this view.
  func toastOverlay() -> some View {
    modifier(ToastOverlayModifier())
  }
}
