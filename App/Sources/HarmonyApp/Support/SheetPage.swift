import SwiftUI

#if os(iOS)
  import Logging
  import UIKit
#endif

extension View {
  /// Makes a page inside a sheet take the system's own sheet look, with base
  /// colors instead of elevated ones.
  ///
  /// Three things, none of them a color:
  /// - A list's or form's own background is hidden, so it never jumps
  ///   between clear and opaque over the sheet's gradual fade.
  /// - The navigation container's background is cleared, so the sheet's own
  ///   background shows: glass at partial detents, opaque at large, with the
  ///   system's change between them.
  /// - The sheet is given `userInterfaceLevel = .base`. UIKit marks every
  ///   presented sheet `.elevated`, which resolves the semantic colors to their
  ///   lifted grays (a #1C1C1E page and #2C2C2E fields in dark). At `.base` the
  ///   same colors resolve as in the main window: a black page and #1C1C1E
  ///   fields in dark, the system's light values in light.
  @ViewBuilder func sheetPage() -> some View {
    #if os(iOS)
      // A list or form swaps its own background in one step when the sheet
      // reaches full height, over UIKit's gradual fade of the sheet's
      // background; hidden, only that fade shows while the sheet is dragged.
      scrollContentBackground(.hidden)
        .containerBackground(.clear, for: .navigation)
        .background(SheetBaseLevel().accessibilityHidden(true))
    #else
      self
    #endif
  }
}

#if os(iOS)
  /// Puts the sheet that contains it at the base interface level.
  private struct SheetBaseLevel: UIViewRepresentable {
    func makeUIView(context: Context) -> SheetBaseLevelView { SheetBaseLevelView() }
    func updateUIView(_ view: SheetBaseLevelView, context: Context) {}
  }

  /// Once in a window, finds the presented controller it lives in and sets
  /// `.base` on it and on its presentation's container view, which draws the
  /// sheet's background. Outside a presentation it does nothing.
  ///
  /// UIKit lifts a sheet again while another sheet stacks on it and only
  /// settles it later, so the view also follows its own level and puts
  /// `.base` back the moment it changes, instead of the page showing the
  /// lifted grays until something else lays it out.
  final class SheetBaseLevelView: UIView {
    private static let logger = Logger(label: "harmony.sheet")

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
      backgroundColor = .clear
      registerForTraitChanges([UITraitUserInterfaceLevel.self]) { (view: SheetBaseLevelView, _) in
        guard view.traitCollection.userInterfaceLevel != .base else { return }
        Self.logger.debug("sheet lifted; putting it back at base")
        view.applyBase()
      }
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      applyBase()
    }

    private func applyBase() {
      guard window != nil, let presented = presentedController else { return }
      Self.setBase(&presented.traitOverrides)
      guard let presentation = presented.presentationController else { return }
      // The sheet's frame (`UIDropShadowView`) draws the full-height
      // background, fading it in as the sheet grows; it takes its traits
      // from the presentation controller, not from the container view.
      Self.setBase(&presentation.traitOverrides)
      if let container = presentation.containerView {
        Self.setBase(&container.traitOverrides)
      }
      // A sheet another sheet covers gets lifted on its frame itself, which
      // beats the presentation controller's level: hold the frame at
      // `.base` too, and put it back whenever UIKit lifts it.
      if let frame = presentation.presentedView, frame !== presented.view {
        Self.setBase(&frame.traitOverrides)
        if watchedFrame !== frame {
          watchedFrame = frame
          frame.registerForTraitChanges([UITraitUserInterfaceLevel.self]) { (frame: UIView, _) in
            guard frame.traitCollection.userInterfaceLevel != .base else { return }
            Self.logger.debug("sheet frame lifted; putting it back at base")
            Self.setBase(&frame.traitOverrides)
          }
        }
      }
    }

    /// The sheet frame whose level changes this view follows.
    private weak var watchedFrame: UIView?

    /// Sets `.base` unless it already is. Reading a level that was never
    /// overridden throws, so presence is checked first.
    private static func setBase(_ overrides: inout UITraitOverrides) {
      if overrides.contains(UITraitUserInterfaceLevel.self), overrides.userInterfaceLevel == .base { return }
      overrides.userInterfaceLevel = .base
    }

    /// The topmost controller above this view, when it was presented.
    private var presentedController: UIViewController? {
      let nearest = sequence(first: next, next: { $0?.next }).first { $0 is UIViewController } as? UIViewController
      guard var controller = nearest else { return nil }
      while let parent = controller.parent { controller = parent }
      return controller.presentingViewController == nil ? nil : controller
    }
  }
#endif
