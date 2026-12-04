import SwiftUI

extension ToolbarItemPlacement {
  /// Keep the sidebar affordance anchored even as Back and menus change.
  static var sidebarButton: Self {
    #if os(iOS)
      .topBarLeading
    #else
      .navigation
    #endif
  }
}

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
      if Platform.isTouchDevice, popMoreDestination == nil {
        ToolbarItem(placement: .sidebarButton) {
          Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
            .accessibilityLabel("Open sidebar")
        }
      }
    }
  }
}

/// Tab roots own their stack. Shortcuts pushed from More inherit its stack.
struct PageStack<Content: View>: View {
  @Environment(\.popMoreDestination) private var popMore
  @ViewBuilder let content: Content

  var body: some View {
    if popMore == nil { NavigationStack { content } } else { content }
  }
}
