import SwiftUI

/// Fixed values the app shares.
enum Constants {
  static let appName = "Harmony"
  /// The Clerk development instance's publishable key. Publishable keys are
  /// made to ship inside apps; never put a Clerk secret key here.
  static let clerkPublishableKey = "pk_test_ZnVubnktc2tpbmstODA5NS5jbGVyay5hY2NvdW50cy5kZXYk"
  static let sidebarAnimation = Animation.spring(response: 0.34, dampingFraction: 0.86)
  static let sidebarSettleDelay = Duration.milliseconds(520)
  static let sidebarRouteCommitDelay = Duration.milliseconds(200)
  static let minimumTapTarget: CGFloat = 44
  /// Height of the floating glass buttons: the profile and New Chat buttons,
  /// and the controls on panels like the add menu's camera and photos.
  static let floatingButtonSize: CGFloat = 46
  /// How far past the sidebar's profile and New Chat buttons a tap still
  /// counts, on every side.
  static let floatingButtonTapOutset: CGFloat = 12
  /// Widest the conversation and composer grow on wide windows.
  static let readableWidth: CGFloat = 760
}
