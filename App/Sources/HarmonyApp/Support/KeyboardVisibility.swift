import Observation
import SwiftUI

/// Whether the software keyboard is up, followed for the app's whole life,
/// so a view that appears while the keyboard is already up knows it at once
/// (a view following the notifications itself would wait for the next one).
@MainActor
@Observable
final class KeyboardVisibility {
  static let shared = KeyboardVisibility()

  private(set) var isUp = false
  /// The keyboard's end frame in screen coordinates the last time a
  /// notification carried one — shared so a view made while the keyboard is
  /// already up still knows where its top edge is.
  private(set) var frame: CGRect?

  private init() {}

  #if os(iOS)
    /// Follows the keyboard coming up until the calling task is cancelled;
    /// run it once from the app's root, beside ``followHides()``.
    func followShows() async {
      for await note in NotificationCenter.default.notifications(named: UIResponder.keyboardWillShowNotification) {
        isUp = true
        record(note)
      }
    }

    /// Follows the keyboard's frame changing until the calling task is
    /// cancelled; run it once from the app's root with ``followShows()``.
    func followChanges() async {
      for await note in NotificationCenter.default.notifications(named: UIResponder.keyboardWillChangeFrameNotification) {
        record(note)
      }
    }

    /// Follows the keyboard going down until the calling task is cancelled.
    func followHides() async {
      for await _ in NotificationCenter.default.notifications(named: UIResponder.keyboardWillHideNotification) {
        isUp = false
        frame = nil
      }
    }

    private func record(_ note: Notification) {
      guard let value = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue
      else { return }
      frame = value.cgRectValue
    }
  #endif
}
