#if os(iOS)
  import SwiftUI
  import UIKit

  /// A window-level pan that closes the sidebar once it is fully open.
  ///
  /// Opening belongs to ``SidebarOpenPanBridge``, so a horizontal drift while
  /// typing, selecting text or scrolling never drags the sidebar. Once this
  /// pan begins, the taps under the finger fail (``SidebarPanCompanions``).
  struct SidebarSurfacePanBridge: UIViewRepresentable {
    var shouldBegin: (CGSize) -> Bool
    var onChanged: (SidebarOpenPanValue) -> Void
    var onEnded: (SidebarOpenPanValue) -> Void

    func makeUIView(context: Context) -> SidebarSurfacePanHostView {
      let view = SidebarSurfacePanHostView()
      configure(view)
      return view
    }

    func updateUIView(_ uiView: SidebarSurfacePanHostView, context: Context) {
      configure(uiView)
    }

    private func configure(_ view: SidebarSurfacePanHostView) {
      view.shouldBegin = shouldBegin
      view.onChanged = onChanged
      view.onEnded = onEnded
    }
  }

  /// Installs the close pan on the window.
  final class SidebarSurfacePanHostView: UIView, UIGestureRecognizerDelegate {
    var shouldBegin: ((CGSize) -> Bool)?
    var onChanged: ((SidebarOpenPanValue) -> Void)?
    var onEnded: ((SidebarOpenPanValue) -> Void)?
    private var recognizer: UIPanGestureRecognizer?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard let window, recognizer == nil else { return }
      let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
      pan.minimumNumberOfTouches = 1
      pan.maximumNumberOfTouches = 1
      pan.cancelsTouchesInView = true
      pan.delaysTouchesBegan = false
      pan.delaysTouchesEnded = false
      pan.delegate = self
      window.addGestureRecognizer(pan)
      recognizer = pan
    }

    isolated deinit {
      if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
    }

    /// Only a scroll view's pan runs alongside: a row's tap or the shield's
    /// tap under the finger fails once the close drag begins, so the swipe
    /// that closes the sidebar never also opens the row it started on
    /// (``SidebarPanCompanions``).
    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      SidebarPanCompanions.mayRecognize(alongside: otherGestureRecognizer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      SidebarPanTouchFilter.accepts(touch, in: window)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
      let velocity = pan.velocity(in: pan.view)
      return shouldBegin?(CGSize(width: velocity.x, height: velocity.y)) ?? true
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
      let value = SidebarOpenPanValue(recognizer: recognizer)
      switch recognizer.state {
      case .began, .changed: onChanged?(value)
      case .ended, .cancelled, .failed: onEnded?(value)
      default: break
      }
    }
  }
#endif
