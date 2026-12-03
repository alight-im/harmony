#if os(iOS)
  import SwiftUI
  import UIKit

  /// Hosts `content` in a hosting controller of its own that takes no safe
  /// area at all, the keyboard's included, and that can reach a little below
  /// the space SwiftUI gives it.
  ///
  /// With the page's keyboard held transparent behind the open sidebar, the
  /// sidebar's layout must not follow it: here no safe area, the keyboard's
  /// included, ever reaches the content, which places its top and bottom by
  /// hand from the window's insets.
  ///
  /// UIKit's scroll edge effects read the keyboard from the window, not from
  /// any safe area, so the content's own view is laid out `bottomOverhang`
  /// taller than its container, by UIKit itself; a taller SwiftUI frame is
  /// clamped back to the window (`SidebarLayerView.bottomOverhang`).
  ///
  /// A sheet, cover or alert presented from inside it is presented by this
  /// hosting controller, and UIKit confines its backdrop (the dimming and
  /// the receding view behind a sheet) to this controller's region. Content
  /// here presents through the shell instead (``PresentFromShellAction``).
  struct KeyboardFreeHost<Content: View>: UIViewControllerRepresentable {
    var bottomOverhang: CGFloat = 0
    @ViewBuilder var content: Content

    func makeUIViewController(context: Context) -> OverhangingHostController {
      let controller = OverhangingHostController()
      controller.bottomOverhang = bottomOverhang
      controller.host.rootView = root(context)
      return controller
    }

    func updateUIViewController(_ controller: OverhangingHostController, context: Context) {
      controller.bottomOverhang = bottomOverhang
      controller.host.rootView = root(context)
    }

    /// The content with everything its surroundings put in the environment,
    /// which a separate hosting controller does not inherit on its own.
    private func root(_ context: Context) -> AnyView {
      AnyView(content.environment(\.self, context.environment))
    }
  }

  /// Holds the hosting controller and lays its view out `bottomOverhang`
  /// below its own bottom edge.
  final class OverhangingHostController: UIViewController {
    let host = UIHostingController(rootView: AnyView(EmptyView()))
    var bottomOverhang: CGFloat = 0 {
      didSet { if bottomOverhang != oldValue { view.setNeedsLayout() } }
    }

    override func viewDidLoad() {
      super.viewDidLoad()
      view.backgroundColor = .clear
      view.clipsToBounds = false
      host.safeAreaRegions = []
      host.view.backgroundColor = .clear
      addChild(host)
      view.addSubview(host.view)
      host.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
      super.viewDidLayoutSubviews()
      var frame = view.bounds
      frame.size.height += bottomOverhang
      if host.view.frame != frame { host.view.frame = frame }
    }
  }
#endif
