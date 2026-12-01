#if os(iOS)
  import SwiftUI
  import UIKit

  /// Shows the add menu in a window above the status bar. When the keyboard
  /// is up, a ``KeyboardFacade`` swaps it for a snapshot drawn under the
  /// menu, so the menu covers the keys while the real keyboard keeps focus.
  @MainActor
  final class FloatingAddMenu {
    static let shared = FloatingAddMenu()
    private var window: UIWindow?
    private var facade: KeyboardFacade?

    func present(
      items: [AddMenuItem], attachPhoto: ((Data) -> String)?, allPhotos: (() -> Void)?, anchor: CGRect,
      composer: CGRect?, in source: UIWindow
    ) {
      guard window == nil, let scene = source.windowScene else { return }
      if attachPhoto != nil { InlinePhotoPanel.prewarm() }
      let facade = KeyboardFacade.capture()
      let root = FloatingAddMenuRoot(
        items: items, anchor: anchor, composer: composer, attachPhoto: attachPhoto, allPhotos: allPhotos,
        hideKeyboard: { [weak facade] in facade?.hideKeyboard() }
      ) { [weak self] item in
        self?.dismiss()
        item?.action()
      }
      let container = UIViewController()
      container.view.backgroundColor = .clear
      if let facade {
        facade.snapshot.frame = facade.frame
        container.view.addSubview(facade.snapshot)
      }
      let host = UIHostingController(rootView: root)
      host.view.backgroundColor = .clear
      host.view.frame = container.view.bounds
      host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      container.addChild(host)
      container.view.addSubview(host.view)
      host.didMove(toParent: container)

      let window = NonKeyWindow(windowScene: scene)
      window.frame = source.frame
      window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 1)
      window.backgroundColor = .clear
      window.overrideUserInterfaceStyle = source.overrideUserInterfaceStyle
      window.rootViewController = container
      window.isHidden = false
      self.window = window
      AddMenuPresence.shared.isOpen = true
      self.facade = facade
      if let facade {
        // Once the snapshot is on screen, so there is never a frame with neither.
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { facade.hideKeyboard() } }
      }
    }

    /// Takes the menu down. With a held keyboard, shows the real one first
    /// and keeps the snapshot a moment while it redraws in its own process.
    func dismiss() {
      guard let window else { return }
      self.window = nil
      AddMenuPresence.shared.isOpen = false
      guard let facade else {
        window.isHidden = true
        return
      }
      facade.close()
      self.facade = nil
      Task {
        await Task.sleepUnlessCancelled(for: .milliseconds(100))
        window.isHidden = true
      }
    }
  }
#endif
