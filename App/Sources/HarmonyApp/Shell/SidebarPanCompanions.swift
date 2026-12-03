#if os(iOS)
  import UIKit

  /// Which of the window's other gesture recognizers may keep tracking a
  /// touch once one of the sidebar's pans (``SidebarOpenPanBridge``,
  /// ``SidebarSurfacePanBridge``) has taken it.
  ///
  /// Only a scroll view's own pan does, so a scroll already in motion is
  /// handed over rather than torn down. Everything else under the finger (a
  /// row's tap, a button's press, a long press, the shield's tap that closes
  /// the sidebar) is a gesture recognizer too, which `cancelsTouchesInView`
  /// does not stop: allowed to recognize alongside the pan, it fired on the
  /// lift that ended the swipe. Denied, UIKit fails it the moment the pan
  /// begins, so a swipe never also taps what it started on.
  @MainActor
  enum SidebarPanCompanions {
    /// Whether `recognizer` may recognize at the same time as a sidebar pan.
    static func mayRecognize(alongside recognizer: UIGestureRecognizer) -> Bool {
      guard let scrollView = recognizer.view as? UIScrollView else { return false }
      return recognizer === scrollView.panGestureRecognizer
    }
  }
#endif
