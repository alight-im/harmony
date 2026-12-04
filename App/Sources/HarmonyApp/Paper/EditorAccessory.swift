#if os(iOS) && !targetEnvironment(macCatalyst)
  import SwiftUI
  import UIKit

  /// The toolbar belongs to the moving editor. Keep it at the keyboard's
  /// last position while UIKit slides both away during an interactive pop.
  struct EditorAccessory<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
      controller.host.rootView = AnyView(content
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.self, context.environment))
    }

    final class Controller: UIViewController {
      let host = UIHostingController(rootView: AnyView(EmptyView()))
      private var following: NSLayoutConstraint?
      private var held: NSLayoutConstraint?

      override func loadView() { view = Container() }

      override func viewDidLoad() {
        super.viewDidLoad()
        host.safeAreaRegions = []
        host.sizingOptions = .intrinsicContentSize
        addChild(host)
        let bar = host.view!
        bar.backgroundColor = .clear
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)
        let bottom = bar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        following = bottom
        NSLayoutConstraint.activate([
          bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
          bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
          bottom,
        ])
        host.didMove(toParent: self)
      }

      override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard let transitionCoordinator, transitionCoordinator.isInteractive, held == nil else { return }
        let bar = host.view!
        let pin = bar.bottomAnchor.constraint(equalTo: view.topAnchor, constant: bar.frame.maxY)
        following?.isActive = false
        pin.isActive = true
        held = pin
        if !transitionCoordinator.animate(alongsideTransition: nil, completion: { [weak self] _ in
          self?.followKeyboard()
        }) { followKeyboard() }
      }

      override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        followKeyboard()
      }

      private func followKeyboard() {
        held?.isActive = false
        held = nil
        following?.isActive = true
      }
    }

    private final class Container: UIView {
      override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let target = super.hitTest(point, with: event)
        return target === self ? nil : target
      }
    }
  }
#endif
