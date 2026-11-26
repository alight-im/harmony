import SwiftUI

/// The plugins half of the Apps page: installed tiles, then the Popular and
/// New & Noteworthy shelves; while searching, the matching plugins.
struct PluginsHome: View {
  let query: String
  let open: (AppsDestination) -> Void
  @Environment(AppModel.self) private var app

  private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

  var body: some View {
    let library = app.apps
    VStack(alignment: .leading, spacing: 0) {
      if library.plugins.isEmpty {
        AppsEmptyView(
          title: "No Apps yet",
          message: "Apps this server offers appear here.",
          systemImage: "puzzlepiece.extension")
      } else if isSearching {
        let results = AppsSearch.filter(library.plugins, by: query)
        if results.isEmpty {
          ContentUnavailableView.search(text: query)
            .padding(.top, 60)
        } else {
          ForEach(results) { PluginRow(plugin: $0, open: open) }
        }
      } else {
        let installed = library.installedPlugins
        if !installed.isEmpty {
          AppsShelfTitle(title: "Installed") { open(.installedPlugins) }
            .padding(.top, 14)
          InstalledPluginStrip(plugins: installed, open: open)
            .padding(.top, 22)
        }
        ForEach([PluginShelf.popular, .newAndNoteworthy], id: \.self) { shelf in
          let plugins = library.plugins(on: shelf)
          if !plugins.isEmpty {
            AppsShelfTitle(title: shelf.title) { open(.shelf(shelf)) }
              .padding(.top, 30)
              .padding(.bottom, 10)
            ForEach(plugins.prefix(4)) { PluginRow(plugin: $0, open: open) }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
