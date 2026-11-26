#if os(iOS)
  import UIKit

  /// Holds a keyboard snapshot and hides the real keyboard once the snapshot
  /// has reached the screen, so there is never a frame with neither.
  final class KeyboardSnapshotHostView: UIView {
    private let facade: KeyboardFacade

    init(facade: KeyboardFacade) {
      self.facade = facade
      super.init(frame: CGRect(origin: .zero, size: facade.frame.size))
      isUserInteractionEnabled = false
      clipsToBounds = true
      addSubview(facade.snapshot)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
      super.layoutSubviews()
      facade.snapshot.frame = bounds
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard window != nil else { return }
      let facade = facade
      CATransaction.setCompletionBlock {
        MainActor.assumeIsolated { facade.hideKeyboard() }
      }
    }
  }
#endif
