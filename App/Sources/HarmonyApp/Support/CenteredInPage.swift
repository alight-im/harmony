import SwiftUI

extension View {
  /// Centers a placeholder in the visible height of the scroll view around
  /// it, below whatever sits above it, instead of at the top of the content.
  func centeredInPage() -> some View {
    frame(maxWidth: .infinity)
      .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height * 0.62 }
  }
}
