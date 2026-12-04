import Foundation
import HarmonyCore
import Testing

@testable import HarmonyApp

@Suite("Apps page logic")
@MainActor
struct AppsLogicTests {
  /// A plugin as the Apps page makes it: through the real `AppListing` the
  /// server syncs, never a test-only initializer.
  private func plugin(_ id: String, _ name: String, tagline: String = "", publisher: String = "OpenAI", installed: Bool = false, shelves: [AppCatalogRecord.Section] = []) -> Plugin {
    Plugin(
      AppListing(
        app: id, version: "1.0", sha256: "",
        details: AppDetails(
          name: name, summary: tagline, description: "", publisher: publisher, icon: nil,
          hasUI: false, hasPlugin: true, hasHelper: false, functions: []),
        installed: installed, enabled: installed, builtIn: false, versions: [], sections: shelves))
  }

  @Test("search matches every word in name, tagline or developer, ignoring case and accents")
  func search() {
    let plugins = [plugin("g", "Gmail", tagline: "Read and manage Gmail"), plugin("d", "Google Drive", tagline: "Drive, Docs, Sheets or Slides")]
    #expect(AppsSearch.filter(plugins, by: "  ").map(\.id) == ["g", "d"])
    #expect(AppsSearch.filter(plugins, by: "drive docs").map(\.id) == ["d"])
    #expect(AppsSearch.filter(plugins, by: "MANAGÉ").map(\.id) == ["g"])
    #expect(AppsSearch.filter(plugins, by: "openai").count == 2)
    #expect(AppsSearch.filter(plugins, by: "calendar").isEmpty)
  }

  @Test("a listing's installed state and sections become the plugin's")
  func listingMapping() {
    let installed = plugin("a", "A", installed: true, shelves: [.popular])
    #expect(installed.isInstalled && installed.isEnabled)
    #expect(installed.shelves == [.popular])
    let catalog = plugin("b", "B", shelves: [.popular, .new])
    #expect(!catalog.isInstalled)
    #expect(catalog.shelves == [.popular, .newAndNoteworthy])
    #expect(installed.publisher == "OpenAI" && installed.name == "A")
  }
}
