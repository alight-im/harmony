#if os(iOS)
  import Logging
  import SwiftUI
  import UIKit

  /// The screen-edge pan that opens the sidebar: a rightward swipe that
  /// starts at the window's left edge, as the system's own edge swipes do.
  struct SidebarOpenPanBridge: UIViewRepresentable {
    var isEnabled: Bool
    var shouldBegin: (CGSize) -> Bool
    var onChanged: (SidebarOpenPanValue) -> Void
    var onEnded: (SidebarOpenPanValue) -> Void

    func makeUIView(context: Context) -> SidebarOpenPanHostView {
      let view = SidebarOpenPanHostView()
      configure(view)
      return view
    }

    func updateUIView(_ uiView: SidebarOpenPanHostView, context: Context) {
      configure(uiView)
    }

    private func configure(_ view: SidebarOpenPanHostView) {
      view.shouldBegin = shouldBegin
      view.onChanged = onChanged
      view.onEnded = onEnded
      view.update(isEnabled: isEnabled)
    }
  }

  /// Installs the open pan on the window as a `UIScreenEdgePanGestureRecognizer`
  /// on the left edge, so only a swipe that starts where the system's edge
  /// swipes start opens the sidebar: the band is UIKit's, the same one the
  /// back swipe uses, not a share of the window of our own. A swipe anywhere
  /// else belongs to the page: it scrolls, selects text, or on a pushed
  /// screen goes back through the navigation controller's content pop.
  ///
  /// It also yields when the touch starts in a text input or a control, or
  /// in something that scrolls sideways and can still move that way.
  ///
  /// Once the pan takes over, every other gesture under the finger fails
  /// (``SidebarPanCompanions``), so a button or row never fires as the
  /// sidebar opens.
  final class SidebarOpenPanHostView: UIView, UIGestureRecognizerDelegate {
    var shouldBegin: ((CGSize) -> Bool)?
    var onChanged: ((SidebarOpenPanValue) -> Void)?
    var onEnded: ((SidebarOpenPanValue) -> Void)?
    private var recognizer: UIScreenEdgePanGestureRecognizer?
    private var isRecognizerEnabled = false
    /// Where the finger landed, in the window. The pan decides whether to
    /// begin only after the finger has moved, and its translation is not
    /// reliable before it begins, so the landing point is kept from the touch.
    private var touchStart: CGPoint?
    private static let logger = Logger(label: "harmony.sidebar")

    override func didMoveToWindow() {
      super.didMoveToWindow()
      installRecognizerIfNeeded()
    }

    func update(isEnabled: Bool) {
      isRecognizerEnabled = isEnabled
      recognizer?.isEnabled = isEnabled
    }

    private func installRecognizerIfNeeded() {
      guard let window, recognizer == nil else { return }
      let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
      pan.edges = .left
      pan.cancelsTouchesInView = true
      pan.delaysTouchesBegan = false
      pan.delaysTouchesEnded = false
      pan.delegate = self
      pan.isEnabled = isRecognizerEnabled
      window.addGestureRecognizer(pan)
      recognizer = pan
    }

    isolated deinit {
      if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      guard SidebarPanTouchFilter.accepts(touch, in: window) else { return false }
      if gestureRecognizer.state == .possible { touchStart = touch.location(in: window) }
      return true
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      SidebarPanCompanions.mayRecognize(alongside: otherGestureRecognizer)
    }

    /// A back swipe waits for this pan to fail, so an edge swipe on a pushed
    /// screen opens the sidebar instead of also going back.
    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      Self.isBackSwipe(otherGestureRecognizer)
    }

    /// Whether `recognizer` is a navigation controller's edge or content pop.
    private static func isBackSwipe(_ recognizer: UIGestureRecognizer) -> Bool {
      var responder: UIResponder? = recognizer.view
      while let current = responder {
        if let navigation = current as? UINavigationController {
          return recognizer === navigation.interactivePopGestureRecognizer
            || recognizer === navigation.interactiveContentPopGestureRecognizer
        }
        responder = current.next
      }
      return false
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
      let velocityPoint = pan.velocity(in: pan.view)
      let start = touchStart ?? pan.location(in: pan.view)
      let decision = beginDecision(pan, velocity: velocityPoint, start: start)
      Self.logger.debug(
        "open pan",
        metadata: [
          "decision": "\(decision)", "startX": "\(Int(start.x))",
          "velocity": "\(Int(velocityPoint.x)),\(Int(velocityPoint.y))",
        ])
      return decision == "begin"
    }

    /// Why the open pan begins or not: "begin", or the reason it yields.
    private func beginDecision(_ pan: UIPanGestureRecognizer, velocity: CGPoint, start: CGPoint) -> String {
      guard let window = pan.view else { return "no window" }
      if SidebarTouchClassifier.touchStartsInTextInput(in: window, at: start) { return "text input or control" }
      // A table or code block that can still scroll back toward its start
      // takes the swipe; the sidebar opens only once it is at its start.
      if SidebarTouchClassifier.touchStartsInScrollableRow(in: window, at: start, towardLeading: velocity.x > 0) {
        return "sideways scroller"
      }
      guard shouldBegin?(CGSize(width: velocity.x, height: velocity.y)) ?? true else { return "shell refused" }
      return "begin"
    }

    @objc private func handlePan(_ recognizer: UIScreenEdgePanGestureRecognizer) {
      let value = SidebarOpenPanValue(recognizer: recognizer)
      switch recognizer.state {
      case .began, .changed: onChanged?(value)
      case .ended, .cancelled, .failed: onEnded?(value)
      default: break
      }
    }
  }

  extension SidebarOpenPanValue {
    /// The recognizer's translation and where its velocity would carry it.
    @MainActor
    init(recognizer: UIPanGestureRecognizer) {
      let translationPoint = recognizer.translation(in: recognizer.view)
      let velocityPoint = recognizer.velocity(in: recognizer.view)
      let translation = CGSize(width: translationPoint.x, height: translationPoint.y)
      self.init(
        translation: translation,
        predictedEndTranslation: CGSize(
          width: translation.width + velocityPoint.x * 0.20,
          height: translation.height + velocityPoint.y * 0.20
        )
      )
    }
  }
#endif
