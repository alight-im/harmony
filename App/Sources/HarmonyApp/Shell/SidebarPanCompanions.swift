#if os(iOS)
  import UIKit

  /// A scroll pan waits for the window pans' direction check. Vertical gestures
  /// and touches reserved for a horizontal scroller pass through at that check.
  @MainActor
  enum SidebarPanCompanions {
    static func shouldWaitForSidebar(_ recognizer: UIGestureRecognizer) -> Bool {
      guard let scrollView = recognizer.view as? UIScrollView else { return false }
      return recognizer === scrollView.panGestureRecognizer
    }
  }
#endif
