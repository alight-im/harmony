import Observation

#if os(iOS) && !targetEnvironment(macCatalyst)
  import UIKit

  /// Lets the composer surface (the rounded card) drive focus of the editor
  /// inside it, so tapping anywhere on the card focuses the editor.
  @MainActor
  @Observable
  final class ComposerEditorProxy {
    @ObservationIgnored weak var textView: UITextView?

    /// Whether the editor has the keyboard, kept by its delegate so views
    /// can follow it (the Work list's composer switches into a new chat on
    /// focus).
    private(set) var isFocused = false

    /// Records the editor gaining or losing the keyboard.
    func focusChanged(_ focused: Bool) {
      if isFocused != focused { isFocused = focused }
    }

    /// Whether the composer has opened out into its composing shape: set a
    /// moment after focus (``ComposerBar/openDelay``) and cleared on blur.
    /// Kept here, not in a view's state, so the views inside the keyboard
    /// dock observe it themselves and animate it; a change carried in
    /// through the dock's root view arrives with animations off.
    private(set) var isOpen = false

    /// Opens or closes the composer's shape.
    func setOpen(_ open: Bool) {
      if isOpen != open { isOpen = open }
    }

    /// Focuses the editor with the caret at the end.
    func focus() {
      guard let textView else { return }
      if !textView.isFirstResponder { textView.becomeFirstResponder() }
      let end = (textView.text as NSString).length
      textView.selectedRange = NSRange(location: end, length: 0)
    }

    /// Dismisses the keyboard.
    func blur() { textView?.resignFirstResponder() }

    /// Whether the person is typing in the editor.
    var isEditing: Bool { textView?.isFirstResponder ?? false }
  }
#else
  /// Focus handle of the composer's editor; the Mac field keeps its own focus.
  @MainActor
  final class ComposerEditorProxy {
    func focus() {}
    func blur() {}
    var isEditing: Bool { false }
    var isFocused: Bool { false }
    var isOpen: Bool { false }
    func setOpen(_ open: Bool) {}
  }
#endif
