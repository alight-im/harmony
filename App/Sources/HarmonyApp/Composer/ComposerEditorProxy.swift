#if os(iOS) && !targetEnvironment(macCatalyst)
  import UIKit

  /// Lets the composer surface (the rounded card) drive focus of the editor
  /// inside it, so tapping anywhere on the card focuses the editor.
  @MainActor
  final class ComposerEditorProxy {
    weak var textView: UITextView?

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
  }
#endif
