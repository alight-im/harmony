#if os(iOS)
  import Logging
  import SwiftUI
  import UIKit

  /// Opens the sidebar with a rightward swipe across the conversation.
  struct SidebarOpenPanBridge: UIViewRepresentable {
    let backdrop: SidebarBackdropCapture
    var isEnabled: Bool
    var shouldBegin: (CGSize) -> Bool
    var onChanged: (SidebarOpenPanValue) -> Void
    var onEnded: (SidebarOpenPanValue) -> Void

    func makeUIView(context: Context) -> SidebarOpenPanHostView {
      let view = SidebarOpenPanHostView()
      backdrop.host = view
      configure(view)
      return view
    }

    func updateUIView(_ uiView: SidebarOpenPanHostView, context: Context) {
      backdrop.host = uiView
      configure(uiView)
    }

    private func configure(_ view: SidebarOpenPanHostView) {
      view.shouldBegin = shouldBegin
      view.onChanged = onChanged
      view.onEnded = onEnded
      view.update(isEnabled: isEnabled)
    }
  }

  /// Opens on a horizontal swipe anywhere the conversation can yield it.
  /// Text selection, controls, horizontal scrollers and navigation back
  /// retain their own gestures.
  final class SidebarOpenPanHostView: UIView, UIGestureRecognizerDelegate {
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
      guard SidebarPanTouchFilter.accepts(touch, in: window),
            !SidebarPanTouchFilter.navigationOwnsGesture(from: touch.view) else { return false }
      if gestureRecognizer.state == .possible { touchStart = touch.location(in: window) }
      return true
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      SidebarPanCompanions.shouldWaitForSidebar(otherGestureRecognizer)
    }

    /// A pushed screen's Back swipe gets first refusal.
    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      Self.isBackSwipe(otherGestureRecognizer)
    }

    /// Whether `recognizer` is a navigation controller's edge or content pop
    /// with a pushed view controller to pop.
    private static func isBackSwipe(_ recognizer: UIGestureRecognizer) -> Bool {
      var responder: UIResponder? = recognizer.view
      while let current = responder {
        if let navigation = current as? UINavigationController {
          guard navigation.viewControllers.count > 1 else { return false }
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
        ),
        velocity: CGSize(width: velocityPoint.x, height: velocityPoint.y),
        cancelled: recognizer.state == .cancelled || recognizer.state == .failed
      )
    }
  }
#endif
