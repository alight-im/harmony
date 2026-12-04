#if os(iOS)
  import UIKit

  /// Decides whether a sidebar pan should yield to what is under the touch.
  enum SidebarTouchClassifier {
    /// Whether the touch that landed at `point` (in `view`) is in a text input,
    /// an active selection or a control, which keep their own drags.
    @MainActor
    static func touchStartsInTextInput(in view: UIView, at point: CGPoint) -> Bool {
      guard let hit = view.hitTest(point, with: nil) else { return false }
      var current: UIView? = hit
      while let candidate = current {
        if let text = candidate as? UITextView, text.isEditable || text.selectedRange.length > 0 { return true }
        if candidate is UITextField || candidate is UIControl { return true }
        current = candidate.superview
      }
      return false
    }

    /// Whether the touch that landed at `point` (in `view`) is in something
    /// that scrolls sideways (a wide table, a code block) and can still move
    /// in the swipe's direction.
    @MainActor
    static func touchStartsInScrollableRow(in view: UIView, at point: CGPoint, towardLeading: Bool) -> Bool {
      var current = view.hitTest(point, with: nil)
      while let candidate = current {
        if let scroll = candidate as? UIScrollView, scroll.isScrollEnabled {
          let inset = scroll.adjustedContentInset
          let minX = -inset.left
          let maxX = scroll.contentSize.width + inset.right - scroll.bounds.width
          if maxX > minX + 1 {
            let canMove = towardLeading ? scroll.contentOffset.x > minX + 0.5 : scroll.contentOffset.x < maxX - 0.5
            if canMove { return true }
          }
        }
        current = candidate.superview
      }
      return false
    }
  }
#endif
