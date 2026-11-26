import SwiftUI

/// A thin strip on the left edge that opens the sidebar by dragging, on the Mac.
struct SidebarOpenEdgeHandleView<G: Gesture>: View {
  var gesture: () -> G

  var body: some View {
    Color.clear
      .frame(width: 28)
      .frame(maxHeight: .infinity)
      .contentShape(Rectangle())
      .simultaneousGesture(gesture(), including: .all)
      .accessibilityHidden(true)
  }
}
