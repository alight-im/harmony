import SwiftUI

/// Centers the new-chat greeting between the header and the docked
/// composer's top edge, following the composer as the keyboard moves it.
struct ChatGreetingArea<Content: View>: View {
  @Environment(DockedComposerMetrics.self) private var metrics
  let dock: ComposerDockLink
  @ViewBuilder var content: Content
  /// The composer's top edge in window coordinates, once the dock reports it.
  @State private var composerTop: CGFloat?

  var body: some View {
    GeometryReader { geometry in
      let frame = geometry.frame(in: .global)
      // The shell can extend the view under the bar, making the local
      // top inset zero. The toolbar and dock both report in window space.
      let center = metrics.toolbarRowCenter ?? (metrics.resolvedTopInset + DockedComposerMetrics.toolbarRowOffset)
      let top = max(geometry.safeAreaInsets.top, center + 22 - frame.minY)
      let bottom = min((composerTop ?? frame.maxY - 120) - frame.minY, geometry.size.height)
      content
        .position(x: geometry.size.width / 2, y: (top + max(bottom, top)) / 2)
    }
    .onAppear {
      dock.onMove = { top in
        if composerTop == nil {
          composerTop = top
        } else {
          #if os(iOS)
          let duration = UIView.inheritedAnimationDuration
          #else
          let duration = 0.0
          #endif
          withAnimation(duration > 0 ? .easeInOut(duration: duration) : nil) { composerTop = top }
        }
      }
    }
  }
}
