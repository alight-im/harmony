#if os(iOS)
  import UIKit

  /// Which touches the sidebar's window-level pans may take.
  ///
  /// The pans sit on the window so they see every touch on the shell, but a
  /// sheet, alert or full-screen cover is in that window too, beside the root
  /// view rather than inside it. A swipe inside one must never slide the shell
  /// underneath, so only touches that land in the root view's own tree count.
  @MainActor
  enum SidebarPanTouchFilter {
    /// Whether `touch` landed on the shell, not on something presented over it.
    static func accepts(_ touch: UITouch, in window: UIWindow?) -> Bool {
      guard let root = window?.rootViewController?.view, let view = touch.view else { return false }
      return view.isDescendant(of: root)
    }
  }
#endif
