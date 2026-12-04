import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// Retains the native tab pages while the compact AlightUI control handles
/// selection, including reselection of the active destination.
struct TouchTabView: View {
  @Environment(AppModel.self) private var model
  @Environment(DockedComposerMetrics.self) private var metrics

  var body: some View {
    GeometryReader { proxy in
      TabView(selection: selection) {
        ForEach(model.visibleTabs, id: \.self) { tab in
          Tab(tab.title, systemImage: tab.systemImage, value: tab) {
            content(tab)
              #if os(iOS)
                .toolbarVisibility(.hidden, for: .tabBar)
              #endif
          }
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if !KeyboardVisibility.shared.isUp {
          AlightCompactTabBar(model.visibleTabs, selection: selection, title: \.title, systemImage: \.systemImage)
            .padding(.bottom, max(0, metrics.resolvedBottomInset - proxy.safeAreaInsets.bottom)
              + AlightMetrics.compactTabBarBottomSpacing)
            .frame(maxWidth: .infinity)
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
