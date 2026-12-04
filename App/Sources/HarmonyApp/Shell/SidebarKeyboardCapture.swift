import Logging
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Keeps the keyboard while the sidebar is open, the way ChatGPT does: the
/// keyboard is swapped for a snapshot that slides away with the page, and the
/// real one stays up and focused but transparent. Closing the sidebar shows
/// the real keyboard again. Choosing another page from the sidebar, or typing
/// into a field of the sidebar, lets the keyboard go instead.
@MainActor
@Observable
final class SidebarKeyboardCapture {
  #if os(iOS)
    /// The held keyboard; its snapshot is on screen while this is set.
    private(set) var facade: KeyboardFacade?
    /// A dropped keyboard to show again once it has gone down out of sight.
    @ObservationIgnored private var dropped: KeyboardFacade?
    /// The field that had the keyboard when it was held, to give it back.
    @ObservationIgnored private weak var field: UIView?
  #endif
  /// Another field took the keyboard while it was held.
  @ObservationIgnored private var interrupted = false
  private static let logger = Logger(label: "harmony.keyboard")

  /// Whether the keyboard is held and its focus still belongs to the page.
  var isHolding: Bool {
    #if os(iOS)
      facade != nil && !interrupted
    #else
      false
    #endif
  }

  /// Holds the keyboard if it is up. Answers whether it is held; when not,
  /// the caller dismisses the keyboard instead.
  func capture() -> Bool {
    #if os(iOS)
      if facade != nil { return true }
      guard dropped == nil, let captured = KeyboardFacade.capture() else { return false }
      interrupted = false
      field = FirstResponder.current()
      facade = captured
      Self.logger.debug("held", metadata: ["field": "\(field.map { String(describing: type(of: $0)) } ?? "none")"])
      return true
    #else
      return false
    #endif
  }

  /// The page under the sidebar is going away: the keyboard leaves with it,
  /// out of sight, and the snapshot goes at once.
  func drop() {
    #if os(iOS)
      guard let facade else { return }
      self.facade = nil
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
      dropped = facade
      field = nil
    #endif
  }

  /// The sidebar has closed: shows the real keyboard again and takes the
  /// snapshot down, or finishes a drop.
  func release() async {
    #if os(iOS)
      if interrupted { drop() }
      if let dropped {
        // Long enough for the keyboard to finish going down unseen.
        // Cancelled or not, the snapshot still comes down.
        await Task.sleepUnlessCancelled(for: .milliseconds(200))
        dropped.close()
        self.dropped = nil
        return
      }
      guard let facade else {
        Self.logger.debug("released with no keyboard held")
        return
      }
      // The real keyboard must be exactly where the snapshot is before they
      // swap, or the swap shows. Should anything have taken the focus away
      // meanwhile, the field gets it back while the keyboard is still
      // transparent, and the snapshot stays until the keyboard is up again.
      if let field, field.window != nil, !field.isFirstResponder {
        Self.logger.debug("field lost focus while held; refocusing")
        field.becomeFirstResponder()
        facade.hideKeyboard()
      }
      await keyboardReturns(to: facade.frame)
      Self.logger.debug(
        "releasing",
        metadata: [
          "held": "\(facade.frame)", "now": "\(KeyboardFacade.currentFrame().map { "\($0)" } ?? "down")",
          "cancelled": "\(Task.isCancelled)",
        ])
      // A sidebar opening again meanwhile keeps the keyboard held.
      guard !Task.isCancelled, self.facade === facade else { return }
      facade.close()
      // The real keyboard redraws in another process; keep the snapshot up
      // until it has.
      await Task.sleepUnlessCancelled(for: .milliseconds(100))
      if self.facade === facade {
        self.facade = nil
        field = nil
      }
    #endif
  }

  /// Follows what can bring the real keyboard back while it is held: coming
  /// back to the app or the keyboard showing again hide it once more; a field
  /// that starts editing takes it over for good.
  func watchKeyboard() async {
    #if os(iOS)
      async let becameActive: Void = follow(UIApplication.didBecomeActiveNotification, hidesAgain: true)
      async let hiding: Void = traceHiding()
      async let showing: Void = follow(UIResponder.keyboardWillShowNotification, hidesAgain: true)
      async let shown: Void = follow(UIResponder.keyboardDidShowNotification, hidesAgain: true)
      async let fieldEditing: Void = follow(UITextField.textDidBeginEditingNotification, hidesAgain: false)
      async let viewEditing: Void = follow(UITextView.textDidBeginEditingNotification, hidesAgain: false)
      _ = await (hiding, becameActive, showing, shown, fieldEditing, viewEditing)
    #endif
  }

  #if os(iOS)
    /// Reacts to each `name`: hides the real keyboard again, or, when
    /// `hidesAgain` is false, hands it over to a field that started editing.
    private func follow(_ name: Notification.Name, hidesAgain: Bool) async {
      for await notification in NotificationCenter.default.notifications(named: name) {
        if hidesAgain {
          keyboardReappeared()
        } else {
          editingBegan(in: notification.object as? UIView)
        }
      }
    }

    /// Logs who sends the keyboard down while it is held.
    private func traceHiding() async {
      for await _ in NotificationCenter.default.notifications(named: UIResponder.keyboardWillHideNotification) {
        guard facade != nil else { continue }
        Self.logger.debug("keyboard hiding while held", metadata: ["interrupted": "\(interrupted)"])
      }
    }

    /// Waits, for at most about half a second, until the real keyboard sits
    /// at `frame`.
    private func keyboardReturns(to frame: CGRect) async {
      for _ in 0..<12 where !Task.isCancelled {
        if let current = KeyboardFacade.currentFrame(),
          abs(current.minY - frame.minY) < 0.5, abs(current.height - frame.height) < 0.5
        {
          return
        }
        guard await Task.sleepUnlessCancelled(for: .milliseconds(40)) else { return }
      }
    }

    private func keyboardReappeared() {
      guard let facade, !interrupted else { return }
      facade.hideKeyboard()
    }

    /// A field started editing while the keyboard is held. The held field
    /// itself starting again (SwiftUI refreshing its focus) keeps the keyboard
    /// transparent; only another field, one in the sidebar, takes it over.
    private func editingBegan(in editor: UIView?) {
      guard let facade, !interrupted else { return }
      if let editor, editor === field {
        facade.hideKeyboard()
        return
      }
      interrupted = true
      field = nil
      facade.close()
    }
  #endif
}
