#if os(iOS)
  import UIKit

  /// A window that never takes the keyboard focus, so the field under an
  /// overlay keeps it.
  final class NonKeyWindow: UIWindow {
    override var canBecomeKey: Bool { false }
  }
#endif
