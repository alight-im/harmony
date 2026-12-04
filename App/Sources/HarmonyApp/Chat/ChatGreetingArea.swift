import SwiftUI

/// Centers the greeting between the navigation bar and the editor itself.
/// Work and attachment controls above the editor never define that boundary.
struct ChatGreetingArea<Content: View>: View {
  let dock: ComposerDockLink
  @ViewBuilder var content: Content
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var appeared = false

  var body: some View {
    let ready = dock.editorTop != nil || !Platform.isTouchDevice
    GeometryReader { geometry in
      let frame = geometry.frame(in: .global)
      let top = geometry.safeAreaInsets.top
      let bottom = dock.editorTop.map { $0 - frame.minY } ?? geometry.size.height
      let visibleBottom = min(max(bottom, top), geometry.size.height)
      content
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 7)
        .position(x: geometry.size.width / 2, y: (top + visibleBottom) / 2)
    }
    .task(id: ready) {
      guard ready, !appeared else { return }
      await Task.yield()
      guard !Task.isCancelled else { return }
      withAnimation(reduceMotion ? nil : .smooth(duration: 0.30)) { appeared = true }
    }
  }
}
