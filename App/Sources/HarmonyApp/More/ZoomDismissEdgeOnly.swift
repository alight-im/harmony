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
      views.object(forKey: id as NSString)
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

      override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let navigationController, let page = navigationController.topViewController,
              page !== navigationController.viewControllers.first,
              view.isDescendant(of: page.view) else { return }
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { interaction in
          interaction.willBegin && interaction.location.x <= 40
            && interaction.velocity.dx > abs(interaction.velocity.dy)
        }
        page.preferredTransition = .zoom(options: options, sourceViewProvider: { [weak self] _ in
          self?.source?()
        })
      }
    }
  }
#endif
