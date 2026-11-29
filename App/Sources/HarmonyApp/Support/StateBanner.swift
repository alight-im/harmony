import HarmonyCore
import HarmonyClient
import HarmonyUI
import SwiftUI

extension View {
  /// Shows `message` as a sticky banner, with `actions`, for as long as it is
  /// not `nil`: a state that lasts, such as a page that changed elsewhere,
  /// told in the app's one banner system (``ToastCenter``) rather than drawn
  /// inside the screen. The banner goes when `message` becomes `nil` or the
  /// view leaves; closing it leaves the state as it was.
  func stateBanner(_ message: String?, systemImage: String? = nil, actions: [ToastAction] = []) -> some View {
    modifier(StateBanner(message: message, systemImage: systemImage, actions: actions))
  }
}

private struct StateBanner: ViewModifier {
  let message: String?
  let systemImage: String?
  let actions: [ToastAction]
  @Environment(ToastCenter.self) private var toasts

  func body(content: Content) -> some View {
    content
      .onChange(of: message, initial: true) { old, new in
        if let new {
          toasts.showSticky(new, systemImage: systemImage, actions: actions)
        } else if let old {
          toasts.dismiss(old)
        }
      }
      .onDisappear {
        if let message { toasts.dismiss(message) }
      }
  }
}
