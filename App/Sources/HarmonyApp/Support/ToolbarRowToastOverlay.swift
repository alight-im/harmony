import HarmonyCore
import HarmonyClient
import HarmonyUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

extension View {
  /// Shows the environment's ``ToastCenter`` messages as Harmony's toasts: a
  /// closable ``ToastBanner`` on the toolbar's button row that a swipe up
  /// puts away, gone on its own after ``ToastLayer/displayDuration`` (longer
  /// for an error).
  ///
  /// On iOS the banner lives in its own window above every sheet, alert and
  /// the keyboard, as a system banner does: a sheet never hides it and never
  /// draws one of its own. On the Mac it sits over this view.
  func toolbarRowToastOverlay() -> some View {
    modifier(ToolbarRowToastOverlay())
  }
}

private struct ToolbarRowToastOverlay: ViewModifier {
  @Environment(ToastCenter.self) private var toastCenter
  @Environment(DockedComposerMetrics.self) private var metrics: DockedComposerMetrics?

  func body(content: Content) -> some View {
    #if os(iOS)
      content.background {
        ToastWindowInstaller(toastCenter: toastCenter, metrics: metrics ?? DockedComposerMetrics())
          .allowsHitTesting(false)
      }
    #else
      content.overlay(alignment: .top) {
        ToastLayer().environment(metrics ?? DockedComposerMetrics())
      }
    #endif
  }
}

/// The toast on screen, on the toolbar's row, and its timer.
private struct ToastLayer: View {
  /// How long a message stays on screen unless closed or swiped away.
  static let displayDuration = Duration.seconds(3)

  @Environment(ToastCenter.self) private var toastCenter

  var body: some View {
    GeometryReader { proxy in
      banner.environment(\.toastWindowTopInset, proxy.safeAreaInsets.top)
    }
  }

  private var banner: some View {
    ZStack(alignment: .top) {
      Color.clear
      if let message = toastCenter.message {
        ToastBanner(
          text: message, systemImage: toastCenter.systemImage, actions: toastCenter.actions,
          onAction: { toastCenter.choose($0) }
        ) { toastCenter.dismiss() }
          .toastRowPlacement()
          .transition(.move(edge: .top).combined(with: .opacity))
          // Swiping it up puts it away, as a system banner.
          .gesture(
            DragGesture(minimumDistance: 8).onEnded { value in
              if value.translation.height < -12 { toastCenter.dismiss() }
            })
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .animation(.harmonySpring, value: toastCenter.message)
    .task(id: toastCenter.message) {
      // A sticky banner stays until it is put away (``ToastCenter/showSticky``).
      guard toastCenter.message != nil, !toastCenter.isSticky else { return }
      // An error asks to stay longer (``ToastCenter/showError(_:)``).
      let duration = max(Self.displayDuration, toastCenter.duration)
      if await Task.sleepUnlessCancelled(for: duration) { toastCenter.dismiss() }
    }
  }
}

#if os(iOS)
  /// Puts a ``ToastLayer`` window on the scene of the view it is drawn in,
  /// and takes it away with that view.
  private struct ToastWindowInstaller: UIViewRepresentable {
    let toastCenter: ToastCenter
    let metrics: DockedComposerMetrics

    func makeUIView(context: Context) -> ToastWindowAnchor {
      ToastWindowAnchor(toastCenter: toastCenter, metrics: metrics)
    }

    func updateUIView(_ anchor: ToastWindowAnchor, context: Context) {}
  }

  /// An empty view whose window's scene gets the toast window.
  private final class ToastWindowAnchor: UIView {
    private let toastCenter: ToastCenter
    private let metrics: DockedComposerMetrics
    private var toastWindow: ToastWindow?

    init(toastCenter: ToastCenter, metrics: DockedComposerMetrics) {
      self.toastCenter = toastCenter
      self.metrics = metrics
      super.init(frame: .zero)
      isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used from a nib") }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard let scene = window?.windowScene else {
        toastWindow?.isHidden = true
        toastWindow = nil
        return
      }
      guard toastWindow?.windowScene !== scene else { return }
      let toastWindow = ToastWindow(windowScene: scene, toastCenter: toastCenter)
      let host = UIHostingController(rootView: ToastLayer().environment(toastCenter).environment(metrics))
      host.view.backgroundColor = .clear
      toastWindow.rootViewController = host
      // Above sheets, alerts and the keyboard, as a system banner.
      toastWindow.windowLevel = .alert + 1
      toastWindow.backgroundColor = .clear
      toastWindow.isHidden = false
      self.toastWindow = toastWindow
    }
  }

  /// A window that only takes touches on the banner, while one shows: the
  /// app under it works as if it were not there.
  private final class ToastWindow: UIWindow {
    private let toastCenter: ToastCenter

    init(windowScene: UIWindowScene, toastCenter: ToastCenter) {
      self.toastCenter = toastCenter
      super.init(windowScene: windowScene)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used from a nib") }

    // Never the key window: the key window gets the shake that opens the
    // feedback sheet and is the window that sheet screenshots, and the
    // app's tint follows it.
    override var canBecomeKey: Bool { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
      guard toastCenter.message != nil, let view = rootViewController?.view else { return nil }
      // The banner's band at the top of the screen; everything else passes
      // through to the app.
      let band = safeAreaInsets.top + ToastBanner.height * 3
      return point.y <= band ? super.hitTest(point, with: event) ?? view : nil
    }
  }
#endif
