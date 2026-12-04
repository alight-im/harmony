#if canImport(KCoreGraphics)
import KCoreGraphics
#else
import CoreGraphics
#endif

/// Pure, UI-independent decision logic for the sidebar's gestures, kept free of
/// SwiftUI and UIKit so it can be tested in isolation.
///
/// The sidebar reacts only to intentional horizontal gestures. It opens with a
/// rightward swipe from the window's left edge, in the band UIKit gives its own
/// edge swipes (``SidebarOpenPanHostView``), and only when the swipe is clearly
/// horizontal and the touch did not start inside a text input (both enforced
/// at the gesture-recognizer layer).
/// Closing is armed only while the sidebar is already fully open.
enum SidebarInteractionPolicy {
  /// A gesture is horizontal only when its horizontal component clearly
  /// dominates the vertical one.
  static let horizontalDominanceRatio: CGFloat = 1.1

  /// The least translation before a surface drag may start, so jitters during
  /// a tap or text selection do not begin a drag.
  static let minimumTranslation: CGFloat = 8

  /// Progress at or above which the sidebar is fully open.
  static let openProgress: CGFloat = 0.99

  /// Progress at or below which the sidebar is fully closed.
  static let closedProgress: CGFloat = 0.01

  /// Whether `size` points mostly sideways.
  static func isHorizontallyDominant(_ size: CGSize) -> Bool {
    abs(size.width) > abs(size.height) * horizontalDominanceRatio
  }

  /// Whether an edge pan should begin opening the sidebar.
  static func shouldBeginOpenPan(isGestureEnabled: Bool, progress: CGFloat, velocity: CGSize) -> Bool {
    guard isGestureEnabled, progress <= closedProgress else { return false }
    guard velocity.width > 0 else { return false }
    return isHorizontallyDominant(velocity)
  }

  /// Whether a pan on the main surface should begin closing the sidebar.
  /// How open the sidebar must be for a close drag to start: most of the
  /// way, so a drag can catch it while it is still settling open.
  static let closableProgress: CGFloat = 0.9

  static func shouldBeginSurfaceClose(progress: CGFloat, velocity: CGSize) -> Bool {
    guard progress >= closableProgress else { return false }
    guard isHorizontallyDominant(velocity) else { return false }
    return velocity.width < 0
  }

  /// The translation-based variant, used once touches are already tracked.
  static func shouldBeginSurfaceClose(progress: CGFloat, translation: CGSize) -> Bool {
    guard progress >= closableProgress else { return false }
    guard abs(translation.width) >= minimumTranslation else { return false }
    guard isHorizontallyDominant(translation) else { return false }
    return translation.width < 0
  }

  /// Maps a drag translation to a progress value in 0...1.
  static func progress(startProgress: CGFloat, translationWidth: CGFloat, openOffset: CGFloat) -> CGFloat {
    let delta = translationWidth / max(openOffset, 1)
    return min(max(startProgress + delta, 0), 1)
  }
}
