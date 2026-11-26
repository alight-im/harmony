#if os(iOS)
  import UIKit

  /// Works around an iOS 27 bug where the keyboard sometimes comes back in
  /// the wrong color scheme (light in dark mode, mostly) after the app
  /// regains focus: each time the app becomes active, the focused field's
  /// keyboard appearance is set again from its trait collection and its input
  /// views reloaded, which makes the system redraw the keyboard in the right
  /// scheme.
  @MainActor
  enum KeyboardSchemeRepair {
    /// Repairs the keyboard every time the app becomes active, until cancelled.
    static func follow() async {
      for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
        repair()
      }
    }

    static func repair() {
      guard let field = FirstResponder.current() else { return }
      let appearance: UIKeyboardAppearance = field.traitCollection.userInterfaceStyle == .dark ? .dark : .light
      switch field {
      case let textView as UITextView: textView.keyboardAppearance = appearance
      case let textField as UITextField: textField.keyboardAppearance = appearance
      default: return
      }
      field.reloadInputViews()
    }
  }
#endif
