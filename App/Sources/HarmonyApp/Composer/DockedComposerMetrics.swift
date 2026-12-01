import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Geometry shared by the composer and sidebar in one Harmony window.
/// Keeping it window-scoped prevents another scene's keyboard or layout from
/// moving this window's bottom bar.
///
/// Where the composer's button row rests is not measured: it follows from
/// the window's bottom safe area and the composer's fixed layout (the dock's
/// gap, the bar's padding and its fixed-height row), so the sidebar's
/// buttons line up with it by construction, whatever the keyboard does.
@MainActor
@Observable
final class DockedComposerMetrics {
  /// From the window's bottom safe area to the composer's bottom edge, when
  /// the keyboard is down.
  static let dockGap: CGFloat = 8

  /// How far the native tab bar lifts the composer on touch devices: the
  /// floating capsule's top sits about 57pt above the home indicator — a
  /// 49pt capsule floating 8pt off it — so the composer keeps ``dockGap``
  /// clear of it. Nothing where the bar does not show. The dock's resting
  /// place rises by this; the keyboard still takes the composer with only
  /// ``dockGap`` above it.
  var tabBarLift: CGFloat {
    Platform.isTouchDevice ? 57 : 0
  }

  /// The current window's height and safe-area insets.
  var windowHeight: CGFloat?
  var topInset: CGFloat?
  var bottomInset: CGFloat?

  /// From this window's bottom to the middle of the resting composer's
  /// button row.
  var rowCenter: CGFloat {
    resolvedBottomInset + Self.dockGap + ComposerBar.rowCenterFromBottom
  }

  /// The window's bottom safe area, read from the window itself until the
  /// composer's dock has reported it.
  var resolvedBottomInset: CGFloat {
    bottomInset ?? Self.keyWindowInsets.bottom
  }

  /// The window's top safe area, read from the window itself until the
  /// composer's dock has reported it.
  var resolvedTopInset: CGFloat {
    topInset ?? Self.keyWindowInsets.top
  }

  private static var keyWindowInsets: (top: CGFloat, bottom: CGFloat) {
    #if os(iOS)
      let scene =
        UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .first { $0.activationState == .foregroundActive }
      let insets = scene?.keyWindow?.safeAreaInsets ?? .zero
      return (insets.top, insets.bottom)
    #else
      return (0, 0)
    #endif
  }

  func updateWindow(height: CGFloat, topInset: CGFloat, bottomInset: CGFloat) {
    if windowHeight.map({ abs($0 - height) > 0.25 }) ?? true { windowHeight = height }
    if self.topInset.map({ abs($0 - topInset) > 0.25 }) ?? true { self.topInset = topInset }
    if self.bottomInset.map({ abs($0 - bottomInset) > 0.25 }) ?? true { self.bottomInset = bottomInset }
  }
}
