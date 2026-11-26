#if os(iOS)
  import Logging
  import SwiftUI
  import UIKit

  /// A window-level pan that opens the sidebar with a rightward swipe from anywhere.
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

  /// Installs the open pan on the window. It begins only on clearly horizontal
  /// motion and never when the touch starts in a text input, so vertical
  /// scrolling and composer text selection are left alone.
  ///
  /// On a pushed screen the swipe is shared with going back: one from the left
  /// edge zone opens the sidebar, and one from further in goes back through the
  /// navigation controller's own content pop. The two never both happen.
  ///
  /// Once the pan takes over it cancels the touches the content was tracking,
  /// so a button or toggle under the finger never fires as the sidebar opens.
  final class SidebarOpenPanHostView: UIView, UIGestureRecognizerDelegate {
    /// How far from the left edge a swipe on a pushed screen opens the sidebar:
    /// the outer fifth of the window, and never less than a thumb's width, so a
    /// natural edge swipe opens the sidebar and only one from the middle goes back.
    static func edgeWidth(windowWidth: CGFloat) -> CGFloat {
      max(windowWidth * 0.2, 44)
    }

    var shouldBegin: ((CGSize) -> Bool)?
    var onChanged: ((SidebarOpenPanValue) -> Void)?
    var onEnded: ((SidebarOpenPanValue) -> Void)?
    private var recognizer: UIPanGestureRecognizer?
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
      let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
      pan.minimumNumberOfTouches = 1
      pan.maximumNumberOfTouches = 1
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
      !Self.isBackSwipe(otherGestureRecognizer)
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

    /// Whether a shown navigation stack has a screen to go back to.
    private func showsPushedScreen() -> Bool {
      guard let root = window?.rootViewController else { return false }
      return Self.pushedScreen(in: root)
    }

    private static func pushedScreen(in controller: UIViewController) -> Bool {
      if controller.presentedViewController != nil { return false }
      if let navigation = controller as? UINavigationController, navigation.viewControllers.count > 1,
        navigation.viewIfLoaded?.window != nil
      {
        return true
      }
      return controller.children.contains { $0.viewIfLoaded?.window != nil && pushedScreen(in: $0) }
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
      // On a pushed screen only the left edge zone opens the sidebar; a swipe
      // from further in goes back.
      let pushed = showsPushedScreen()
      if pushed, start.x > Self.edgeWidth(windowWidth: window.bounds.width) {
        return "back swipe from the middle"
      }
      guard shouldBegin?(CGSize(width: velocity.x, height: velocity.y)) ?? true else {
        return pushed ? "shell refused (pushed)" : "shell refused"
      }
      return "begin"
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
