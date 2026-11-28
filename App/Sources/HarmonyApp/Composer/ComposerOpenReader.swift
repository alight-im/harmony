import SwiftUI

/// Reads whether the composer is open (its composing shape) inside the view
/// tree that draws it, so the change animates there.
///
/// On iOS the composer lives in the keyboard dock's own hosting controller,
/// and everything the chat screen passes into it arrives with animations
/// off. Reading ``ComposerEditorProxy/isOpen`` here, in a body the dock's
/// hosting controller evaluates, makes the opening an update of that tree
/// alone, which runs ``ComposerBar/morph``.
struct ComposerOpenReader<Content: View>: View {
  let proxy: ComposerEditorProxy
  /// Keeps the composer open regardless of focus: there is text or a file
  /// waiting.
  var holdsOpen: Bool
  @ViewBuilder var content: (Bool) -> Content

  var body: some View {
    let open = proxy.isOpen || holdsOpen
    content(open)
      .animation(ComposerBar.morph, value: open)
  }
}
