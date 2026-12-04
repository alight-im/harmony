import Foundation

/// Joins the docked composer and the message list behind it.
///
/// The dock reports where the composer's top edge is, in window coordinates,
/// from UIKit layout, which runs inside the keyboard's animation when the
/// keyboard moves, so the list can follow it.
@MainActor
final class ComposerDockLink {
  /// The composer's top edge, once known.
  private(set) var top: CGFloat?
  /// Called with the new top edge whenever it moves, and at once with the current one.
  var onMove: ((CGFloat) -> Void)? {
    didSet { if let top { onMove?(top) } }
  }

  /// End frame in screen coordinates and UIKit's keyboard animation parameters.
  var onKeyboardFrame: ((CGRect?, TimeInterval, UInt) -> Void)?

  /// Records a new top edge.
  func moved(to top: CGFloat) {
    guard self.top.map({ abs($0 - top) > 0.25 }) ?? true else { return }
    self.top = top
    onMove?(top)
  }
}
