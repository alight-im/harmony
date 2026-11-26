import SwiftUI

/// Adds the sidebar's drag gesture to the main surface when enabled.
struct SidebarDragGestureModifier<G: Gesture>: ViewModifier {
  let isEnabled: Bool
  let mask: GestureMask
  let gesture: G

  @ViewBuilder
  func body(content: Content) -> some View {
    if isEnabled {
      content.simultaneousGesture(gesture, including: mask)
    } else {
      content
    }
  }
}
