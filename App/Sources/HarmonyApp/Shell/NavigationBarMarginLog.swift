#if os(iOS) && DEBUG && !KIOS
  import Logging
  import ObjectiveC.runtime
  import UIKit

  /// Debug-only: logs when a navigation bar's leading layout margin falls
  /// under 8 points, which puts a large title flush against the page's edge.
  /// The line names the bar's margins and, for every view above it, its
  /// class, frame, layout margins and safe area, so the view that loses its
  /// margin can be found.
  ///
  /// Uses private-free runtime only: `layoutMarginsDidChange` on
  /// `UINavigationBar` is replaced with a version that checks, then calls
  /// the original.
  @MainActor
  enum NavigationBarMarginLog {
    static func install() { _ = installed }

    private static let logger = Logger(label: "harmony.navbar-margins")
    private typealias Callback = @convention(c) (UIView, Selector) -> Void
    /// Bars already reported at their current margin, so one bar is logged
    /// once per change rather than on every pass.
    private static var reported: [ObjectIdentifier: CGFloat] = [:]

    private static let installed: Void = {
      let selector = #selector(UIView.layoutMarginsDidChange)
      guard let method = class_getInstanceMethod(UINavigationBar.self, selector) else { return }
      let original = unsafeBitCast(method_getImplementation(method), to: Callback.self)
      let block: @convention(block) (UIView) -> Void = { bar in
        original(bar, selector)
        MainActor.assumeIsolated { check(bar) }
      }
      // Adds the method to UINavigationBar itself when it only inherits it,
      // so UIView's own implementation is left alone.
      let replacement = imp_implementationWithBlock(block)
      if !class_addMethod(UINavigationBar.self, selector, replacement, method_getTypeEncoding(method)) {
        method_setImplementation(method, replacement)
      }
    }()

    private static func check(_ bar: UIView) {
      let leading = bar.directionalLayoutMargins.leading
      let key = ObjectIdentifier(bar)
      guard leading < 8, bar.window != nil, reported[key] != leading else {
        if leading >= 8 { reported[key] = nil }
        return
      }
      reported[key] = leading
      var chain: [String] = []
      var view: UIView? = bar
      while let current = view {
        let margins = current.directionalLayoutMargins
        let safe = current.safeAreaInsets
        chain.append(
          "\(type(of: current)) frame=\(current.frame.integral) margins=\(Int(margins.leading))/\(Int(margins.trailing)) "
            + "safe=\(Int(safe.left))/\(Int(safe.right)) preserves=\(current.preservesSuperviewLayoutMargins) "
            + "fromSafe=\(current.insetsLayoutMarginsFromSafeArea)")
        view = current.superview
      }
      logger.info("navigation bar lost its leading margin", metadata: ["leading": "\(leading)", "chain": "\(chain.joined(separator: " | "))"])
    }
  }
#elseif os(iOS) && DEBUG
  /// The replacement-platform margin log. Method replacement is specific to the platform object
  /// runtime; KiOS owns the navigation-bar implementation directly, so there is no platform hook to
  /// install here.
  @MainActor
  enum NavigationBarMarginLog {
    static func install() {}
  }
#endif
