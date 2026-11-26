import SwiftUI

extension View {
  /// Lets taps land up to `outset` beyond the view on every side, without
  /// moving it or anything around it.
  func expandedTapArea(_ outset: CGFloat) -> some View {
    padding(outset)
      .contentShape(Rectangle())
      .padding(-outset)
  }
}
