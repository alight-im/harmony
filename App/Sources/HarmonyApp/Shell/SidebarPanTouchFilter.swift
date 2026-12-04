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
    /// A pushed page owns horizontal navigation, including zoom gestures
    /// that aren't the navigation controller's standard pop recognizers.
    /// During an interactive pop the stack can already contain just its root.
    static func navigationOwnsGesture(from view: UIView?) -> Bool {
      var responder: UIResponder? = view
      while let current = responder {
        if let navigation = current as? UINavigationController,
           navigation.viewControllers.count > 1 || navigation.transitionCoordinator != nil {
          return true
        }
        responder = current.next
      }
      return false
    }

    /// Whether `touch` landed on the shell, not on something presented over it.
    static func accepts(_ touch: UITouch, in window: UIWindow?) -> Bool {
      guard let root = window?.rootViewController?.view, let view = touch.view else { return false }
      return view.isDescendant(of: root)
    }
  }
#endif
