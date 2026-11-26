import Foundation

/// Decides whether the message list should keep following the streaming output
/// at the bottom, or hold the user's current scroll position.
///
/// Rules (the user's explicit requirement: never reset the user's scroll;
/// resume following only when explicitly requested):
/// - Follow state only ever changes while the user is *actively scrolling*.
///   A content reflow or layout change (e.g. a response finishing, the keyboard
///   toggling) NEVER flips follow state, so the user is never yanked.
/// - While following, scrolling up past `threshold` stops following.
/// - Once stopped, following resumes only when the user brings the list all the
///   way back to the bottom (within `resumeEpsilon`) or via an explicit action
///   (send / scroll-to-bottom button), which set follow directly.
enum ScrollFollowPolicy {
  /// How close to the very bottom (in points) counts as "returned to bottom"
  /// for the purpose of resuming follow. Deliberately small so proximity alone
  /// never resumes following.
  static let resumeEpsilon: CGFloat = 8

  static func shouldFollowBottom(
    distanceFromBottom: CGFloat,
    isUserInteracting: Bool,
    wasFollowing: Bool,
    threshold: CGFloat
  ) -> Bool {
    guard isUserInteracting else {
      // Passive change (content/layout): preserve state, never yank.
      return wasFollowing
    }
    if wasFollowing {
      // Keep following until the user clearly pulls away from the bottom.
      return distanceFromBottom <= threshold
    }
    // Resume only when the user has returned essentially to the bottom.
    return distanceFromBottom <= resumeEpsilon
  }

  static func shouldShowScrollToBottomButton(
    isFollowing: Bool,
    distanceFromBottom: CGFloat,
    threshold: CGFloat
  ) -> Bool {
    !isFollowing && distanceFromBottom > threshold
  }
}
