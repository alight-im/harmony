import SwiftUI

/// The composer and the floating menu use the same plus throughout the transition.
struct ComposerPlusGlyph: View {
  var body: some View {
    Image(systemName: "plus")
      .font(.title2.weight(.medium))
  }
}
