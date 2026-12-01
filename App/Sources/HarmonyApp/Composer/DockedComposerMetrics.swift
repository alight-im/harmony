import HarmonyCore
import HarmonyClient
import AlightUI
import HarmonyUI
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

  /// The space between the composer's bottom edge and the tab bar
  /// platter's top edge, as AlightUI's ``FloatingTabBarGeometry`` measures
  /// the platter.
  static let tabBarSpacing: CGFloat = 10

  /// How far the composer rises before the platter has been measured once:
  /// the lift that cleared the native 62-point platter, which clears the
  /// shorter tuned one too.
  static let fallbackTabBarLift: CGFloat = 34

  /// How far the native tab bar lifts the composer on touch devices: enough
  /// for the composer to end ``tabBarSpacing`` above the platter's top edge
  /// as UIKit actually laid it out (``FloatingTabBarGeometry``). Nothing
  /// where the bar does not show. The dock's resting place rises by this;
  /// the keyboard still takes the composer with only ``dockGap`` above it.
  var tabBarLift: CGFloat {
    guard Platform.isTouchDevice else { return 0 }
    guard let platterTop = FloatingTabBarGeometry.shared.platterTopFromBottom else {
      return Self.fallbackTabBarLift
    }
    // The dock rests its composer `max(inset, gap) + gap + lift` above the
    // window's bottom; solve for the composer ending the spacing above the
    // platter's measured top.
    let resting = max(resolvedBottomInset, Self.dockGap) + Self.dockGap
    return max(0, platterTop + Self.tabBarSpacing - resting)
  }

  /// The latest middle of a toolbar button's label, from the window's top,
  /// as ``View/reportsToolbarButtonRow()`` measured it, whatever it was.
  /// Kept raw: whether it is the button row depends on the top safe area,
  /// which can settle after the reading, so ``toolbarRowCenter`` judges it
  /// when it is read, never once when it is written.
  var reportedToolbarRowCenter: CGFloat? {
    didSet { rememberToolbarRow() }
  }

  /// The last toolbar row a toolbar reported while the window's top safe
  /// area was known, and that safe area: kept across launches, updated as
  /// each toolbar shows, and used when a reading is missing or a window
  /// reads its inset as zero before it is laid out (which put banners under
  /// the status bar).
  @ObservationIgnored private(set) var rememberedToolbarRow: (center: CGFloat, topInset: CGFloat)? = {
    let defaults = UserDefaults.standard
    let center = defaults.double(forKey: DockedComposerMetrics.rememberedCenterKey)
    let inset = defaults.double(forKey: DockedComposerMetrics.rememberedInsetKey)
    return center > 0 && inset > 0 ? (CGFloat(center), CGFloat(inset)) : nil
  }()

  private static let rememberedCenterKey = "toast.toolbarRow.center"
  private static let rememberedInsetKey = "toast.toolbarRow.topInset"

  /// Saves the reported row when it fits under a known, nonzero top inset.
  private func rememberToolbarRow() {
    let inset = resolvedTopInset
    guard inset > 0, let center = toolbarRowCenter(below: inset) else { return }
    guard rememberedToolbarRow.map({ $0.center != center || $0.topInset != inset }) ?? true else { return }
    rememberedToolbarRow = (center, inset)
    UserDefaults.standard.set(Double(center), forKey: Self.rememberedCenterKey)
    UserDefaults.standard.set(Double(inset), forKey: Self.rememberedInsetKey)
  }

  /// The middle of the navigation bar's button row, from the window's top:
  /// the toolbar's latest reading while it lies in the row under the
  /// window's current top safe area, else nil.
  ///
  /// Judged here, against the inset as it is now, because a reading taken
  /// while the inset was still unknown or zero (a launch before the scene
  /// is active, a bar laid out before the status bar) must neither be
  /// accepted for good nor shut out the right one that follows.
  var toolbarRowCenter: CGFloat? {
    toolbarRowCenter(below: resolvedTopInset)
  }

  /// The toolbar's latest reading while it lies in the row under
  /// `topInset`, a safe area the caller read itself, else nil.
  func toolbarRowCenter(below topInset: CGFloat) -> CGFloat? {
    guard let reported = reportedToolbarRowCenter, Self.toolbarRow(below: topInset).contains(reported)
    else { return nil }
    return reported
  }

  /// Where the middle of the navigation bar's button row can be, from the
  /// window's top. On iOS 27 the 44-point buttons center about 2 points
  /// under the top safe area (measured on iPhone), so a little either side.
  static func toolbarRow(below topInset: CGFloat) -> ClosedRange<CGFloat> {
    (topInset - 16)...(topInset + 30)
  }

  /// The button row's usual middle below the top safe area, used until a
  /// toolbar button has reported the real one.
  static let toolbarRowOffset: CGFloat = 2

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

  /// The safe area of the app's window, for before the dock reports it.
  /// An active scene's window first, but a scene still coming to the
  /// foreground counts too: at launch none is active yet, and zero there
  /// would put the toasts under the status bar.
  private static var keyWindowInsets: (top: CGFloat, bottom: CGFloat) {
    #if os(iOS)
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      let scene =
        scenes.first { $0.activationState == .foregroundActive }
        ?? scenes.first { $0.activationState == .foregroundInactive }
      let window = scene?.keyWindow ?? scene?.windows.first
      let insets = window?.safeAreaInsets ?? .zero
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
