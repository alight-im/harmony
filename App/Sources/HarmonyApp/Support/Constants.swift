import SwiftUI

/// Fixed values the app shares.
enum Constants {
  static let appName = "Harmony"
  /// The sidebar's open and close: quick and settled, with no wobble.
  static let sidebarAnimation = Animation.spring(response: 0.28, dampingFraction: 0.9)
  static let sidebarSettleDelay = Duration.milliseconds(520)
  static let sidebarRouteCommitDelay = Duration.milliseconds(200)
  /// How far past the sidebar's profile and New Chat buttons a tap still
  /// counts, on every side.
  static let floatingButtonTapOutset: CGFloat = 12
}
