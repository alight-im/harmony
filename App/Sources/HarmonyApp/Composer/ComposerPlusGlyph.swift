import SwiftUI

/// The composer's +: SF Symbols' `plus` drawn larger than the text around
/// it, as ChatGPT and Claude draw theirs, with the same stroke weight. One
/// view for the button and the + the open add menu carries out, so the two
/// always match.
struct ComposerPlusGlyph: View {
  var body: some View {
    Image(systemName: "plus")
      .font(.system(size: 22, weight: .regular))
  }
}
