import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// The touch-device navigation: AlightUI's ``AlightTabView`` (the native tab
/// bar, icon-only and made smaller) over the five sections — Chat,
/// Projects, Work, Apps and Library. Drawn inside the main surface, bar and
/// all, it slides away with the page when the sidebar opens.
///
/// The route still decides what the live tab shows — a page, a conversation
/// or the new-chat screen — just as on the Mac; Catalyst keeps the sidebar.
/// The bar takes the window's bottom safe area, so scroll content inside a
/// tab clears it on its own, while the composer lifts over it by
/// ``DockedComposerMetrics/tabBarLift``.
struct TouchTabView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    AlightTabView(selection: selection) {
      ForEach(HarmonyTab.allCases, id: \.self) { tab in
        AlightTab(tab.title, systemImage: tab.systemImage, value: tab) {
          content(tab)
        }
      }
    }
  }

  /// The bar's selection: the route's tab to read, ``AppModel/select(_:)``
  /// to set, so a tap does exactly what tapping the section meant before.
  private var selection: Binding<HarmonyTab> {
    Binding(get: { model.selectedTab }, set: { model.select($0) })
  }

  /// What a tab shows: its own route (``AppModel/route(for:)``), kept
  /// loaded while another tab is up, so coming back finds the page,
  /// conversation, scroll position and draft as they were. The bar shows
  /// only the selected tab's page, so its composer is the only one in the
  /// window.
  private func content(_ tab: HarmonyTab) -> some View {
    RoutedSurfaceContent(route: model.route(for: tab))
  }
}
