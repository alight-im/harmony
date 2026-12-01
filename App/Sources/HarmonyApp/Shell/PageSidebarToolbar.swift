import SwiftUI

extension View {
  /// The sidebar button at the leading edge of a top-level page's navigation
  /// bar, on a phone where the sidebar slides over the page.
  func pageSidebarToolbar() -> some View {
    modifier(PageSidebarToolbar())
  }
}

/// Adds the sidebar button to a top-level page's navigation bar.
private struct PageSidebarToolbar: ViewModifier {
  @Environment(\.openSidebar) private var openSidebar

  func body(content: Content) -> some View {
    content.toolbar {
      if Platform.isTouchDevice {
        ToolbarItem(placement: .navigation) {
          Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
            .accessibilityLabel("Open sidebar")
        }
      }
    }
  }
}
