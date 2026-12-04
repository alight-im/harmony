import SwiftUI

/// Fixed values the app shares.
enum Constants {
  static let appName = "Harmony"
  /// Show or hide the pinned sidebar beside the page.
  static let sidebarAnimation = Animation.spring(response: 0.36, dampingFraction: 0.96)
  static let sidebarRouteCommitDelay = Duration.milliseconds(200)
  /// How far past the sidebar's profile and New Chat buttons a tap still
  /// counts, on every side.
  static let floatingButtonTapOutset: CGFloat = 12
}
