import Foundation
import Observation

#if canImport(UIKit)
  import UIKit
#endif

/// Joins the docked composer and the message list behind it.
///
/// The dock reports where the composer's top edge is, in window coordinates,
/// from UIKit layout, which runs inside the keyboard's animation when the
/// keyboard moves, so whatever `onMove` changes moves with it. The list hands
/// the dock its scroll view, so the scroll view's soft bottom edge forms
/// behind the composer and down through the keyboard, as it does behind a
/// system bar.
@MainActor
@Observable
final class ComposerDockLink {
  /// Top of the dock stack, including work controls, for transcript insets.
  private(set) var top: CGFloat?
  private var barOffset: CGFloat = 0

  /// Top of the editor itself in window coordinates.
  var editorTop: CGFloat? { top.map { $0 + barOffset } }

  /// Records where the editor begins within the dock stack.
  func positionEditor(at offset: CGFloat) {
    guard abs(barOffset - offset) > 0.25 else { return }
    barOffset = offset
  }
  /// Called with the new top edge whenever it moves, and at once with the current one.
  @ObservationIgnored var onMove: ((CGFloat) -> Void)? {
    didSet { if let top { onMove?(top) } }
  }

  /// Records a new top edge.
  func moved(to top: CGFloat) {
    guard self.top.map({ abs($0 - top) > 0.25 }) ?? true else { return }
    self.top = top
    onMove?(top)
  }

  #if canImport(UIKit)
    /// The message list's scroll view, whose edge effects the composer (at
    /// the bottom) and the header (at the top) shape.
    @ObservationIgnored weak var scrollView: UIScrollView? {
      didSet {
        guard scrollView !== oldValue else { return }
        for observer in scrollViewObservers.values { observer(scrollView) }
      }
    }
    @ObservationIgnored private var scrollViewObservers: [ObjectIdentifier: (UIScrollView?) -> Void] = [:]

    /// Calls `observer` with the list's scroll view whenever it changes, and
    /// at once with the current one; a later call for the same `owner`
    /// replaces its observer.
    func observeScrollView(for owner: AnyObject, _ observer: @escaping (UIScrollView?) -> Void) {
      scrollViewObservers[ObjectIdentifier(owner)] = observer
      observer(scrollView)
    }

    /// Stops calling `owner`'s observer.
    func stopObservingScrollView(for owner: AnyObject) {
      scrollViewObservers[ObjectIdentifier(owner)] = nil
    }
  #endif
}
