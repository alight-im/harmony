import Foundation
import HarmonyPluginKit
import HarmonyPluginWire
import KwiftUI

/// Alight, the account's pages, as a Harmony Wasm app: the page tree, and a
/// page with its title and text.
///
/// Titles are editable and new pages can be added. The body is shown read
/// only: Alight shows Harmony's typed blocks (docs/PAGES.md) and does not
/// edit them yet.
struct AlightView: View {
  @State private var openPage: String?

  var body: some View {
    Group {
      if let id = openPage, let page = HarmonyPages.page(id) {
        AlightPageView(page: page) { openPage = nil }
      } else {
        AlightTreeView { openPage = $0 }
      }
    }
    .onAppear { HarmonyPages.watch() }
  }
}
