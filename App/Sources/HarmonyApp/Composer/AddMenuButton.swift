#if os(iOS)
  import SwiftUI
  import UIKit

  /// The + button. Tapping it opens the add menu over the keyboard, in a
  /// window of its own, with the keyboard held as a snapshot under it.
  struct AddMenuButton<Label: View>: UIViewRepresentable {
    let items: [AddMenuItem]
    /// Adds a photo's bytes to the composer and answers its attachment id;
    /// nil hides Camera and Photos.
    var attachPhoto: ((Data) -> String)?
    var allPhotos: (() -> Void)?
    /// The composer's frame in the window, which the open menu lines up with.
    var composerFrame: CGRect?
    let isEnabled: Bool
    @ViewBuilder let label: () -> Label

    func makeUIView(context: Context) -> UIButton {
      let button = UIButton(type: .custom)
      let host = UIHostingController(rootView: label())
      // Otherwise the label shifts with the keyboard's safe area.
      host.safeAreaRegions = []
      host.view.backgroundColor = .clear
      host.view.isUserInteractionEnabled = false
      host.view.translatesAutoresizingMaskIntoConstraints = false
      button.addSubview(host.view)
      NSLayoutConstraint.activate([
        host.view.leadingAnchor.constraint(equalTo: button.leadingAnchor),
        host.view.trailingAnchor.constraint(equalTo: button.trailingAnchor),
        host.view.topAnchor.constraint(equalTo: button.topAnchor),
        host.view.bottomAnchor.constraint(equalTo: button.bottomAnchor),
      ])
      context.coordinator.host = host
      button.addAction(
        UIAction { [weak button, coordinator = context.coordinator] _ in
          guard let button, let window = button.window else { return }
          FloatingAddMenu.shared.present(
            items: coordinator.items, attachPhoto: coordinator.attachPhoto, allPhotos: coordinator.allPhotos,
            anchor: button.convert(button.bounds, to: window), composer: coordinator.composerFrame, in: window)
        }, for: .touchUpInside)
      return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
      context.coordinator.host?.rootView = label()
      context.coordinator.items = items
      context.coordinator.attachPhoto = attachPhoto
      context.coordinator.allPhotos = allPhotos
      context.coordinator.composerFrame = composerFrame
      button.isEnabled = isEnabled
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
      CGSize(width: 44, height: 44)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator {
      var host: UIHostingController<Label>?
      var items: [AddMenuItem] = []
      var attachPhoto: ((Data) -> String)?
      var allPhotos: (() -> Void)?
      var composerFrame: CGRect?
    }
  }
#endif
