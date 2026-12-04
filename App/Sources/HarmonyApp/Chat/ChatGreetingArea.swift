import SwiftUI

/// Centers the greeting between the navigation bar and the editor itself.
/// Work and attachment controls above the editor never define that boundary.
struct ChatGreetingArea<Content: View>: View {
  let dock: ComposerDockLink
  @ViewBuilder var content: Content

  var body: some View {
    GeometryReader { geometry in
      let frame = geometry.frame(in: .global)
      let top = geometry.safeAreaInsets.top
      let bottom = dock.editorTop.map { $0 - frame.minY } ?? geometry.size.height
      let visibleBottom = min(max(bottom, top), geometry.size.height)
      content
        .position(x: geometry.size.width / 2, y: (top + visibleBottom) / 2)
        .animation(.easeOut(duration: 0.25), value: dock.editorTop)
    }
  }
}
