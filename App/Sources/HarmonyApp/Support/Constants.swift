import SwiftUI

/// Fixed values the app shares.
enum Constants {
  static let appName = "Harmony"
  /// The sidebar's open and close: quick and settled, with no wobble.
  static let sidebarAnimation = Animation.spring(response: 0.28, dampingFraction: 0.9)
  static let sidebarSettleDelay = Duration.milliseconds(520)
  static let sidebarRouteCommitDelay = Duration.milliseconds(200)
  static let minimumTapTarget: CGFloat = 44
  /// Height of the floating glass buttons: the profile and New Chat buttons,
  /// and the controls on panels like the add menu's camera and photos.
  static let floatingButtonSize: CGFloat = 46
  /// How far past the sidebar's profile and New Chat buttons a tap still
  /// counts, on every side.
  static let floatingButtonTapOutset: CGFloat = 12
  /// Shared horizontal gutter for the touch transcript and composer.
  static let chatSideInset: CGFloat = 20
  /// Widest the conversation and composer grow on wide windows.
  static let readableWidth: CGFloat = 760
}
