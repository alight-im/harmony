#if os(iOS) && !KIOS
  import Logging
  import ObjectiveC.runtime
  import UIKit

  /// Stands in for the system keyboard while something covers or moves it.
  ///
  /// Since iOS 17 the keyboard is drawn outside the app, so no app view can
  /// sit above it or move it. Instead this snapshots the keyboard, makes the
  /// real one transparent (it stays up and keeps focus), and hands back the
  /// snapshot for the app to draw where the keyboard should appear.
  ///
  /// Uses private UIKit API (`UIKeyboard.activeKeyboard`,
  /// `UIKeyboard.usesInputSystemUI`, `UIKeyboard.setKeyboardAlpha:`). Every
  /// lookup is checked at runtime; if any is missing, or no keyboard is on
  /// screen, `capture()` returns nil and callers fall back to dismissing it.
  @MainActor
  final class KeyboardFacade {
    let snapshot: UIView
    private weak var source: UIView?

    /// Draw into the page capture before blurring so the keyboard and page
    /// share a continuous filter even across their boundary.
    func draw(in window: UIWindow) -> Bool {
      guard let source, let host = source.window, host.windowScene === window.windowScene else { return false }
      return source.drawHierarchy(in: window.convert(frame, from: host), afterScreenUpdates: false)
    }
    /// The keyboard's frame in its window.
    let frame: CGRect
    private let setAlpha: (CGFloat) -> Void
    private var isClosed = false
    private static let logger = Logger(label: "harmony.keyboard")

    private init(snapshot: UIView, frame: CGRect, setAlpha: @escaping (CGFloat) -> Void) {
      self.snapshot = snapshot
      self.frame = frame
      self.setAlpha = setAlpha
    }

    static func capture() -> KeyboardFacade? {
      typealias AlphaSetter = @convention(c) (AnyObject, Selector, CGFloat) -> Void

      guard let keyboardClass = NSClassFromString("UIKeyboard"),
        let setKeyboardAlpha = classMethod(keyboardClass, "setKeyboardAlpha:", as: AlphaSetter.self)
      else {
        logger.debug("capture failed", metadata: ["reason": "no setKeyboardAlpha"])
        return nil
      }
      guard let (source, frame) = onScreenKeyboard(logsFailure: true) else { return nil }
      guard let raw = source.snapshotView(afterScreenUpdates: true) else {
        logger.debug("capture failed", metadata: ["reason": "no snapshot"])
        return nil
      }
      logger.debug("captured", metadata: ["frame": "\(frame)", "source": "\(type(of: source))"])
      let snapshot = UIView(frame: CGRect(origin: .zero, size: frame.size))
      snapshot.clipsToBounds = true
      snapshot.isUserInteractionEnabled = false
      raw.frame = snapshot.bounds
      snapshot.addSubview(raw)

      let selector = NSSelectorFromString("setKeyboardAlpha:")
      let facade = KeyboardFacade(snapshot: snapshot, frame: frame) {
        setKeyboardAlpha(keyboardClass, selector, $0)
      }
      facade.source = source
      return facade
    }

    /// Hides the real keyboard. Call once the snapshot is on screen so there
    /// is never a frame with neither.
    func hideKeyboard() {
      guard !isClosed else { return }
      setAlpha(0)
    }

    /// Shows the real keyboard again. Keep the snapshot up a moment longer,
    /// since the keyboard redraws in another process.
    func close() {
      guard !isClosed else { return }
      isClosed = true
      setAlpha(1)
    }

    /// Where the real keyboard is in its window right now, or nil when it is
    /// down (or cannot be found).
    static func currentFrame() -> CGRect? {
      onScreenKeyboard(logsFailure: false)?.frame
    }

    /// The input host can report a frame even while the keyboard is
    /// transitioning and the active keyboard view is detached.
    static func inputHostFrame() -> CGRect? {
      guard let host = inputHost(), let window = host.window else { return nil }
      let frame = host.convert(host.bounds, to: window)
      guard frame.height > 1, frame.minY < window.bounds.maxY - 1 else { return nil }
      return frame
    }

    /// The view that draws the keyboard and its frame in its window, when a
    /// keyboard is up.
    private static func onScreenKeyboard(logsFailure: Bool) -> (view: UIView, frame: CGRect)? {
      typealias Getter = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
      typealias BoolGetter = @convention(c) (AnyObject, Selector) -> Bool
      func fail(_ reason: String) -> (view: UIView, frame: CGRect)? {
        if logsFailure { logger.debug("capture failed", metadata: ["reason": "\(reason)"]) }
        return nil
      }
      guard let keyboardClass = NSClassFromString("UIKeyboard") else { return fail("no UIKeyboard") }
      guard let active = classMethod(keyboardClass, "activeKeyboard", as: Getter.self),
        let usesInputSystemUI = classMethod(keyboardClass, "usesInputSystemUI", as: BoolGetter.self)
      else { return fail("missing class methods") }
      // The input system presents the keyboard in a separate window.
      // Its visible host can supply a native snapshot even when the
      // active keyboard view is unavailable to the app.
      let remote = usesInputSystemUI(keyboardClass, NSSelectorFromString("usesInputSystemUI"))
      let object = remote ? nil : active(keyboardClass, NSSelectorFromString("activeKeyboard"))?.takeUnretainedValue()
      // On iOS 27 the active keyboard view is often out of any window; the
      // input host in the keyboard's window draws it then.
      let source: UIView
      if let keyboard = object as? UIView, keyboard.window != nil {
        source = visibleHost(of: keyboard)
      } else if let host = inputHost() {
        source = host
      } else {
        return fail(object == nil ? "no activeKeyboard" : "keyboard has no window and no input host")
      }
      guard let window = source.window else { return fail("keyboard has no window") }
      let frame = source.convert(source.bounds, to: window)
      // A keyboard that is down, or nearly so, is not up.
      guard frame.height > 1, frame.minY < window.bounds.maxY - 1 else {
        return fail("keyboard down, frame \(frame) window \(window.bounds)")
      }
      return (source, frame)
    }

    /// The view that hosts the keyboard in the app's keyboard window, when it
    /// shows one.
    private static func inputHost() -> UIView? {
      let windows = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)
      for window in windows {
        let name = NSStringFromClass(type(of: window))
        guard name.contains("RemoteKeyboard") || name.contains("TextEffects") else { continue }
        if let host = find(named: "UIInputSetHostView", in: window), host.bounds.height > 1 { return host }
      }
      return nil
    }

    private static func find(named name: String, in view: UIView) -> UIView? {
      if NSStringFromClass(type(of: view)) == name { return view }
      for subview in view.subviews {
        if let found = find(named: name, in: subview) { return found }
      }
      return nil
    }

    /// Walks up from the keyboard view to the largest ancestor that is still
    /// fully on screen, which is the view that draws the keyboard's backdrop.
    private static func visibleHost(of keyboard: UIView) -> UIView {
      var view = keyboard
      while let window = view.window, let parent = view.superview,
        parent.convert(parent.bounds, to: window).minY > 0
      {
        view = parent
      }
      return view
    }

    private static func classMethod<T>(_ cls: AnyClass, _ name: String, as type: T.Type) -> T? {
      guard let method = class_getClassMethod(cls, NSSelectorFromString(name)) else { return nil }
      return unsafeBitCast(method_getImplementation(method), to: type)
    }
  }
#elseif os(iOS)
  import UIKit

  /// The replacement-platform keyboard facade. KiOS draws and owns keyboard presentation in the
  /// application's own process rather than through a separate system keyboard object, so there is no
  /// foreign keyboard view for this facade to snapshot, hide or restore. Capture deliberately fails and
  /// callers use their ordinary keyboard path.
  @MainActor
  final class KeyboardFacade {
    let snapshot: UIView
    /// The keyboard's frame in its window.
    let frame: CGRect

    private init(snapshot: UIView, frame: CGRect) {
      self.snapshot = snapshot
      self.frame = frame
    }

    func draw(in window: UIWindow) -> Bool { false }
    static func capture() -> KeyboardFacade? { nil }

    func hideKeyboard() {}

    func close() {}

    static func currentFrame() -> CGRect? { nil }

    static func inputHostFrame() -> CGRect? { nil }
  }
#endif
