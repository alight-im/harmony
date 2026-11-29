import HarmonyCore
import HarmonyClient
import HarmonyUI
import SwiftUI

extension View {
  /// Shows `message` as a banner each time it becomes a new message: every
  /// error a person sees is a banner, never inline (AGENTS.md, Errors). The
  /// view keeps showing what it did, so the person can try again.
  func errorBanner(_ message: String?) -> some View {
    modifier(ErrorBanner(message: message))
  }
}

private struct ErrorBanner: ViewModifier {
  let message: String?
  @Environment(ToastCenter.self) private var toasts

  func body(content: Content) -> some View {
    content.onChange(of: message, initial: true) { _, message in
      if let message { toasts.showError(message) }
    }
  }
}
