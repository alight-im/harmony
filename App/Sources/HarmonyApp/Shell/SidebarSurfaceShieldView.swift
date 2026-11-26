import SwiftUI

/// Covers the main surface while the sidebar opens or is open, so nothing on
/// the page under it scrolls, types or fires; tapping it closes the sidebar.
///
/// On iOS it is a UIKit view: SwiftUI's hit testing alone does not keep
/// touches from the page's UIKit scroll views. The sidebar's own pans live on
/// the window, so dragging the sidebar closed still works over it.
struct SidebarSurfaceShieldView: View {
  let close: () -> Void

  var body: some View {
    #if os(iOS)
      SidebarSurfaceShieldRepresentable(close: close)
        .accessibilityLabel("Close sidebar")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, close)
    #else
      Color.clear
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .accessibilityLabel("Close sidebar")
    #endif
  }
}
