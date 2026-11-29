#if os(iOS)
  import Logging
  import UIKit

  /// Gives the navigation and tab controllers back their system layout
  /// margins once the sidebar has closed.
  ///
  /// While the sidebar slides the page, the page's UIKit host sits away from
  /// the screen's leading edge, and UIKit drops the controllers' leading
  /// system margin to 0 there. Only their container moves, never their own
  /// views, so nothing makes UIKit work the margin out again once the page
  /// is back: large titles stayed flush against the edge. Turning
  /// `viewRespectsSystemMinimumLayoutMargins` off and on has each such
  /// controller recompute it (NavigationBarMarginLog finds the case).
  @MainActor
  enum NavigationMarginRestore {
    private static let logger = Logger(label: "harmony.navbar-margins")

    /// Restores every controller on screen whose leading margin is under
    /// the system's minimum.
    static func restore() {
      var restored = 0
      for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
        for window in scene.windows {
          if let root = window.rootViewController { restored += visit(root) }
        }
      }
      if restored > 0 { logger.info("navigation margins restored", metadata: ["controllers": "\(restored)"]) }
    }

    private static func visit(_ controller: UIViewController) -> Int {
      var restored = 0
      if controller is UINavigationController || controller is UITabBarController,
        let view = controller.viewIfLoaded, view.window != nil,
        view.directionalLayoutMargins.leading < controller.systemMinimumLayoutMargins.leading
      {
        controller.viewRespectsSystemMinimumLayoutMargins = false
        controller.viewRespectsSystemMinimumLayoutMargins = true
        view.setNeedsLayout()
        restored += 1
      }
      for child in controller.children { restored += visit(child) }
      if let presented = controller.presentedViewController { restored += visit(presented) }
      return restored
    }
  }
#endif
