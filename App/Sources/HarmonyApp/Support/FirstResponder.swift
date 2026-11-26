#if os(iOS)
  import UIKit

  /// Finds the view that holds the keyboard focus in any of the app's windows.
  @MainActor
  enum FirstResponder {
    static func current() -> UIView? {
      UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)
        .lazy.compactMap { find(in: $0) }.first
    }

    private static func find(in view: UIView) -> UIView? {
      if view.isFirstResponder { return view }
      for subview in view.subviews {
        if let found = find(in: subview) { return found }
      }
      return nil
    }
  }
#endif
