import HarmonyUI
import SwiftUI

/// The touch-device navigation: a native tab bar over the four sections —
/// Chat, Projects, Work and Library — icon-only (HarmonyUI's
/// ``HarmonyTabView``). Drawn inside the main surface, bar and all, it
/// slides away with the page when the sidebar opens.
///
/// The route still decides what the live tab shows — a page, a conversation
/// or the new-chat screen — just as on the Mac; Catalyst keeps the sidebar.
/// The bar takes the window's bottom safe area, so scroll content inside a
/// tab clears it on its own, while the composer lifts over it by
/// ``DockedComposerMetrics/tabBarLift``.
struct TouchTabView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HarmonyTabView(HarmonyTab.allCases, selection: selection, iconStyle: .system) { tab in
      content(tab)
    }
  }

  /// The bar's selection: the route's tab to read, ``AppModel/select(_:)``
  /// to set, so a tap does exactly what tapping the section meant before.
  private var selection: Binding<HarmonyTab> {
    Binding(get: { model.selectedTab }, set: { model.select($0) })
  }

  /// What a tab shows: the live tab — the one ``AppModel/selectedTab``
  /// names — carries the routed surface content. The rest stay empty so no
  /// second copy of a screen (its composer dock included) mounts under the
  /// live one.
  @ViewBuilder
  private func content(_ tab: HarmonyTab) -> some View {
    if model.selectedTab == tab {
      RoutedSurfaceContent()
    }
  }
}
