import SwiftUI

extension View {
  /// Reports where this navigation-bar button's row sits in the window, so
  /// toasts can line up with the toolbar (``DockedComposerMetrics/toolbarRowCenter``).
  /// Apply it to the label of a button in a system toolbar.
  func reportsToolbarButtonRow() -> some View {
    modifier(ToolbarButtonRowReporter())
  }
}

/// Writes the label's vertical middle, in window coordinates, into the
/// window's metrics: a system toolbar centers its buttons' glass on their
/// labels, so it is the middle of the toolbar's button row.
private struct ToolbarButtonRowReporter: ViewModifier {
  @Environment(DockedComposerMetrics.self) private var metrics: DockedComposerMetrics?

  func body(content: Content) -> some View {
    content.onGeometryChange(for: CGFloat.self) { proxy in
      proxy.frame(in: .global).midY
    } action: { center in
      // Every reading is kept, the latest winning: whether it is the row
      // (a label outside a laid-out bar reads somewhere else) is judged
      // when the toasts read it, against the top safe area as it is then
      // (``DockedComposerMetrics/toolbarRowCenter``). Judging it here
      // would compare it with an inset that may not have settled yet.
      guard let metrics, metrics.reportedToolbarRowCenter != center else { return }
      metrics.reportedToolbarRowCenter = center
    }
  }
}
