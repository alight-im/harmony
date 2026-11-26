#if os(iOS)
  import UIKit

  /// Stops every scroll view that is moving when the sidebar starts to open.
  /// `scrollDisabled` only refuses new drags: a finger already scrolling the
  /// page, or a flick still decelerating, would keep the page moving under
  /// the sidebar.
  @MainActor
  enum ScrollMotionStopper {
    static func stopAll() {
      let windows = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)
      for window in windows { stop(in: window) }
    }

    private static func stop(in view: UIView) {
      if let scroll = view as? UIScrollView, scroll.isTracking || scroll.isDragging || scroll.isDecelerating {
        // Turning the pan off and on cancels the touch it is following.
        scroll.panGestureRecognizer.isEnabled = false
        scroll.panGestureRecognizer.isEnabled = true
        // Setting the offset it already has ends a deceleration, inside the
        // content's bounds so no bounce is left half done.
        let inset = scroll.adjustedContentInset
        let limit = CGPoint(
          x: max(scroll.contentSize.width + inset.right - scroll.bounds.width, -inset.left),
          y: max(scroll.contentSize.height + inset.bottom - scroll.bounds.height, -inset.top))
        let offset = CGPoint(
          x: min(max(scroll.contentOffset.x, -inset.left), limit.x),
          y: min(max(scroll.contentOffset.y, -inset.top), limit.y))
        scroll.setContentOffset(offset, animated: false)
      }
      for subview in view.subviews { stop(in: subview) }
    }
  }
#endif
