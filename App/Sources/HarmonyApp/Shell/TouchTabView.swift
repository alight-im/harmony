import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// Harmony’s touch destinations, using AlightUI's native ``AlightTabView``.
struct TouchTabView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    AlightTabView(selection: selection) {
      ForEach(model.visibleTabs, id: \.self) { tab in
        if case .plugin(let id) = tab, let plugin = model.pinnedPlugin(id) {
          AlightTab(plugin.name, systemImage: symbol(for: plugin), value: tab) { content(tab) }
        } else if let symbol = tab.systemImage {
          AlightTab(tab.title, systemImage: symbol, value: tab) { content(tab) }
        } else {
          #if os(iOS)
            AlightTab(tab.title, image: Face.outlineMask, selectedImage: Face.filledMask, value: tab) { content(tab) }
          #else
            AlightTab(tab.title, image: Face.navigationIcon, value: tab) { content(tab) }
          #endif
        }
      }
    }
    .onChange(of: model.preferences.preferences?.navigationLayout) { _, layout in model.receiveLayout(layout) }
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
  private func symbol(for plugin: Plugin) -> String {
    if case .symbol(let name, _, _) = plugin.icon { return name.replacingOccurrences(of: ".fill", with: "") }
    return "app"
  }

  private func content(_ tab: HarmonyTab) -> some View {
    RoutedSurfaceContent(route: model.route(for: tab))
  }
}
