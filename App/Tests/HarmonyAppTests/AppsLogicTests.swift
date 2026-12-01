import Foundation
import Testing

@testable import HarmonyApp

@Suite("Apps page logic")
@MainActor
struct AppsLogicTests {
  private func plugin(_ id: String, _ name: String, tagline: String = "", installed: Bool = false, shelves: Set<PluginShelf> = []) -> Plugin {
    Plugin(
      id: id, name: name, tagline: tagline, publisher: "OpenAI", summary: "", icon: .code,
      isInstalled: installed, isEnabled: installed, shelves: shelves, prompts: [], apps: [], skills: [],
      permission: "Allow read", accounts: [], readActions: [], information: [])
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

  @Test("installing enables, uninstalling removes from installed, shelves keep order")
  func library() {
    let library = AppsLibrary(plugins: [
      plugin("a", "A", installed: true, shelves: [.popular]),
      plugin("b", "B", shelves: [.popular, .newAndNoteworthy]),
    ])
    #expect(library.installedPlugins.map(\.id) == ["a"])
    library.install("b")
    #expect(library.plugin("b")?.isEnabled == true)
    #expect(library.installedPlugins.map(\.id) == ["a", "b"])
    library.uninstall("a")
    #expect(library.installedPlugins.map(\.id) == ["b"])
    #expect(library.plugin("a")?.isEnabled == false)
    #expect(library.plugins(on: .popular).map(\.id) == ["a", "b"])
    #expect(library.plugins(on: .newAndNoteworthy).map(\.id) == ["b"])
  }
}
