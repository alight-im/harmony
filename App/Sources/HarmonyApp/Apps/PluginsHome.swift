import SwiftUI

struct PluginsHome: View {
  let query: String
  @Environment(AppModel.self) private var app

  var body: some View {
    let library = app.apps
    if library.plugins.isEmpty {
      ContentUnavailableView("No Apps", systemImage: "puzzlepiece.extension")
    } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let results = AppsSearch.filter(library.plugins, by: query)
      if results.isEmpty {
        ContentUnavailableView.search(text: query)
      } else {
        ForEach(results) { PluginRow(plugin: $0) }
      }
    } else {
      let installed = library.installedPlugins
      if !installed.isEmpty {
        Section {
          NavigationLink {
            AppsDestinationView(destination: .installedPlugins)
          } label: {
            LabeledContent("Installed Apps", value: installed.count.formatted())
          }
        }
      }
      ForEach([PluginShelf.popular, .newAndNoteworthy], id: \.self) { shelf in
        let plugins = library.plugins(on: shelf)
        if !plugins.isEmpty {
          Section(shelf.title) {
            ForEach(plugins.prefix(4)) { PluginRow(plugin: $0) }
            if plugins.count > 4 {
              NavigationLink("See All") { AppsDestinationView(destination: .shelf(shelf)) }
            }
          }
        }
      }
    }
  }
}
