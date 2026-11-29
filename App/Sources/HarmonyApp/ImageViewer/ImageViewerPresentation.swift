import HarmonyCore
import HarmonyClient
import HarmonyUI
import SwiftUI

#if os(iOS)
  import UIKit
#endif

extension View {
  /// Shows `image` in the shared ``ImageViewer`` while it is set, zooming out
  /// of the thumbnail marked with ``SwiftUI/View/imageViewerSource(_:in:)``
  /// and back into it.
  ///
  /// On iOS the viewer is presented by UIKit with the system's zoom
  /// transition, whose own swipe closes it, following the finger back into
  /// the thumbnail. UIKit's transition, not SwiftUI's, because only UIKit
  /// lets that swipe start on a diagonal as well as straight down
  /// (``ImageViewerZoom``). On the Mac it is a sheet.
  ///
  /// - Parameter findInChat: Opens a conversation by id; given only where
  ///   Find in Chat belongs (the Library).
  func imageViewer(
    _ image: Binding<ViewedImage?>, in namespace: Namespace.ID, findInChat: ((String) -> Void)? = nil
  ) -> some View {
    #if os(iOS)
      modifier(ImageViewerPresenting(image: image, findInChat: findInChat))
    #else
      sheet(item: image) { image in
        ImageViewer(image: image, findInChat: findInChat).frame(minWidth: 640, minHeight: 480)
      }
    #endif
  }

  /// Marks this thumbnail as where the viewer for the image `id` zooms from.
  func imageViewerSource(_ id: String, in namespace: Namespace.ID) -> some View {
    #if os(iOS)
      background(ImageViewerSourceAnchor(id: id).allowsHitTesting(false))
    #else
      self
    #endif
  }
}

#if os(iOS)
  /// The zoom transition's options: its swipe to close may start up to
  /// about 50° off straight down, where the system's own starts only close
  /// to vertical. Everything after the start is the system's.
  @MainActor
  enum ImageViewerZoom {
    static func transition(from id: String) -> UIViewController.Transition {
      let options = UIViewController.Transition.ZoomOptions()
      options.interactiveDismissShouldBegin = { context in
        let velocity = context.velocity
        return context.willBegin || (velocity.dy > 0 && abs(velocity.dx) <= velocity.dy * 1.2)
      }
      return .zoom(options: options) { _ in ImageViewerSources.view(for: id) }
    }
  }

  /// The thumbnails on screen, by image id, that the viewer zooms from.
  @MainActor
  enum ImageViewerSources {
    private static let views = NSMapTable<NSString, UIView>.strongToWeakObjects()

    static func register(_ view: UIView, for id: String) { views.setObject(view, forKey: id as NSString) }

    /// The thumbnail for `id` while it is in a window.
    static func view(for id: String) -> UIView? {
      guard let view = views.object(forKey: id as NSString), view.window != nil else { return nil }
      return view
    }
  }

  /// An empty view the size of its thumbnail, registered under the image's id.
  private struct ImageViewerSourceAnchor: UIViewRepresentable {
    let id: String

    func makeUIView(context: Context) -> UIView {
      let view = UIView()
      view.isUserInteractionEnabled = false
      ImageViewerSources.register(view, for: id)
      return view
    }

    func updateUIView(_ view: UIView, context: Context) { ImageViewerSources.register(view, for: id) }
  }

  /// Presents and dismisses the viewer as `image` is set and cleared, and
  /// clears it when the viewer is closed by its swipe or Close.
  private struct ImageViewerPresenting: ViewModifier {
    @Binding var image: ViewedImage?
    let findInChat: ((String) -> Void)?
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
      content.background(
        ImageViewerPresenter(
          image: image,
          makeViewer: { [app, toasts, findInChat] image in
            AnyView(ImageViewer(image: image, findInChat: findInChat).environment(app).environment(toasts))
          },
          onClosed: { image = nil }
        )
        .allowsHitTesting(false))
    }
  }

  private struct ImageViewerPresenter: UIViewRepresentable {
    let image: ViewedImage?
    let makeViewer: (ViewedImage) -> AnyView
    let onClosed: () -> Void

    func makeUIView(context: Context) -> ImageViewerPresenterView { ImageViewerPresenterView() }

    func updateUIView(_ view: ImageViewerPresenterView, context: Context) {
      view.show(image, makeViewer: makeViewer, onClosed: onClosed)
    }
  }

  final class ImageViewerPresenterView: UIView {
    private weak var viewer: ImageViewerHostingController?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used from a nib") }

    func show(_ image: ViewedImage?, makeViewer: (ViewedImage) -> AnyView, onClosed: @escaping () -> Void) {
      if let image {
        guard viewer == nil, var presenter = window?.rootViewController else { return }
        while let next = presenter.presentedViewController, !next.isBeingDismissed { presenter = next }
        let viewer = ImageViewerHostingController(rootView: makeViewer(image))
        viewer.onClosed = onClosed
        viewer.modalPresentationStyle = .fullScreen
        viewer.preferredTransition = ImageViewerZoom.transition(from: image.id)
        presenter.present(viewer, animated: true)
        self.viewer = viewer
      } else if let viewer, !viewer.isBeingDismissed, viewer.presentingViewController != nil {
        viewer.dismiss(animated: true)
      }
    }
  }

  /// The presented viewer; tells its presenter once it is gone, however it
  /// was closed.
  final class ImageViewerHostingController: UIHostingController<AnyView> {
    var onClosed: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
      super.viewDidDisappear(animated)
      if isBeingDismissed || presentingViewController == nil { onClosed?() }
    }
  }
#endif
