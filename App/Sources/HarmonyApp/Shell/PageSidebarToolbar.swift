import SwiftUI

/// Pops a destination opened inside ``MoreScreen`` back to the More grid.
struct MoreDestinationDismissAction: Sendable {
  private let action: @MainActor @Sendable () -> Void

  init(_ action: @escaping @MainActor @Sendable () -> Void) {
    self.action = action
  }

  @MainActor func callAsFunction() {
    action()
  }
}

extension EnvironmentValues {
  /// Pops a destination opened inside ``MoreScreen`` back to the More grid.
  @Entry var popMoreDestination: MoreDestinationDismissAction? = nil
}

extension View {
  /// The sidebar button at the leading edge of a top-level page's navigation
  /// bar, on a phone where the sidebar slides over the page. When nested
  /// inside ``MoreScreen``, shows a Back button instead.
  func pageSidebarToolbar() -> some View {
    modifier(PageSidebarToolbar())
  }
}

/// Adds the sidebar or nested-back button to a page's navigation bar.
private struct PageSidebarToolbar: ViewModifier {
  @Environment(\.openSidebar) private var openSidebar
  @Environment(\.popMoreDestination) private var popMoreDestination

  func body(content: Content) -> some View {
    content.toolbar {
      if Platform.isTouchDevice {
        ToolbarItem(placement: .navigation) {
          if let popMoreDestination {
            Button { popMoreDestination() } label: {
              Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .reportsToolbarButtonRow()
            }
            .accessibilityLabel("Back")
          } else {
            Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
              .accessibilityLabel("Open sidebar")
          }
        }
      }
    }
  }
}
