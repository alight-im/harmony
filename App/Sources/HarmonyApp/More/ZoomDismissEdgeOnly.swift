#if os(iOS)
  import SwiftUI
  import UIKit

  /// Scoped to one More grid. Lazy rows can disappear or be recreated while
  /// their destination is open, so resolve the source at the time of the pop.
  @MainActor
  final class MoreZoomSources {
    private let views = NSMapTable<NSString, UIView>.strongToWeakObjects()

    func register(_ view: UIView, for id: String) {
      views.setObject(view, forKey: id as NSString)
    }

    func source(for id: String) -> UIView? {
      guard let view = views.object(forKey: id as NSString), !view.bounds.isEmpty else { return nil }
      return view
    }
  }

  struct MoreZoomSource: UIViewRepresentable {
    let sources: MoreZoomSources
    let id: String

    func makeUIView(context: Context) -> UIView {
      let view = UIView()
      view.isUserInteractionEnabled = false
      view.layer.cornerCurve = .continuous
      view.layer.cornerRadius = MoreCard.cornerRadius
      return view
    }

    func updateUIView(_ view: UIView, context: Context) {
      sources.register(view, for: id)
    }
  }

  /// SwiftUI's matched zoom handles entry. Give just the pushed controller
  /// a directional UIKit zoom for the return trip. Its scrolling and the
  /// gestures of the tab controller and of deeper pages stay untouched.
  struct ZoomDismissEdgeOnly: UIViewControllerRepresentable {
    let sources: MoreZoomSources
    let id: String

    func makeUIViewController(context: Context) -> Host { Host() }

    func updateUIViewController(_ host: Host, context: Context) {
      host.source = { sources.source(for: id) }
    }

    final class Host: UIViewController {
      var source: (() -> UIView?)?
      private weak var configuredPage: UIViewController?
      private weak var configuredTransition: UIViewController.Transition?

      override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // UIKit calls this again when an interactive pop is cancelled.
        // Leave the active zoom and its navigation bar transaction intact.
        if let coordinator = transitionCoordinator,
           coordinator.animate(alongsideTransition: nil, completion: { [weak self] _ in
             self?.configureReturn()
           }) { return }
        configureReturn()
      }

      private func configureReturn() {
        guard let navigationController, let page = navigationController.topViewController,
              page !== navigationController.viewControllers.first,
              !page.isMovingFromParent, !page.isBeingDismissed,
              let container = page.viewIfLoaded, view.window != nil,
              view.isDescendant(of: container) else { return }
        if configuredPage === page, let configuredTransition,
           page.preferredTransition === configuredTransition { return }
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { [weak page] interaction in
          // The location is sampled after movement starts, so a fast edge
          // swipe can be far inside the page. UIKit owns hit testing.
          let rtl = page?.viewIfLoaded?.effectiveUserInterfaceLayoutDirection == .rightToLeft
          return interaction.willBegin && SidebarInteractionPolicy.isBackSwipe(
            velocity: CGSize(width: interaction.velocity.dx, height: interaction.velocity.dy),
            rightToLeft: rtl)
        }
        let transition = UIViewController.Transition.zoom(options: options, sourceViewProvider: { [weak self] _ in
          self?.source?()
        })
        page.preferredTransition = transition
        configuredPage = page
        configuredTransition = transition
      }
    }
  }
#endif
