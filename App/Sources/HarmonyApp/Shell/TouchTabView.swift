import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// Harmony’s touch destinations, with the shared lens strip sliding alongside the page.
struct TouchTabView: View {
  @Environment(AppModel.self) private var model

  @Environment(DockedComposerMetrics.self) private var metrics

  var body: some View {
    GeometryReader { container in
      VStack(spacing: 0) {
        tabPages
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .zIndex(1)
        if !KeyboardVisibility.shared.isUp {
          lensStrip
            .padding(.bottom, max(0, metrics.resolvedBottomInset - container.safeAreaInsets.bottom))
        }
      }
    }
  }

  private var tabPages: some View {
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
  }

  private var lensStrip: some View {
    AlightLensTabBar(model.visibleTabs, selection: selection, title: \.title, symbol: \.systemImage,
      bottomExtension: metrics.resolvedBottomInset)
      .onGeometryChange(for: CGFloat?.self) { proxy in
        metrics.windowHeight.map { $0 - proxy.frame(in: .global).minY }
      } action: { distance in
        if let distance, distance > 0 { FloatingTabBarGeometry.shared.record(platterTopFromBottom: distance) }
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
