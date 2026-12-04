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
        CatalogHeading(title: "Installed", destination: .installedPlugins)
        ViewThatFits(in: .horizontal) {
          strip(installed, limit: 5)
          strip(installed, limit: 4)
          strip(installed, limit: 3)
          strip(installed, limit: 2)
        }
        .padding(.vertical, 8)
      }
      ForEach([PluginShelf.popular, .newAndNoteworthy], id: \.self) { shelf in
        let plugins = library.plugins(on: shelf)
        if !plugins.isEmpty {
          CatalogHeading(title: shelf.title, destination: .shelf(shelf))
          ForEach(plugins.prefix(4)) { PluginRow(plugin: $0) }
        }
      }
    }
  }

  private func strip(_ plugins: [Plugin], limit: Int) -> some View {
    let shown = plugins.prefix(limit)
    let rest = plugins.count - shown.count
    return HStack(spacing: 12) {
      ForEach(shown) { plugin in
        NavigationLink {
          AppsDestinationView(destination: .plugin(plugin.id))
        } label: {
          PluginIconView(icon: plugin.icon, size: AppsStyle.rowIcon)
        }
        .accessibilityLabel(plugin.name)
      }
      if rest > 0 {
        NavigationLink {
          AppsDestinationView(destination: .installedPlugins)
        } label: {
          Text("+\(rest)").font(.headline).minimumScaleFactor(0.7)
            .frame(width: AppsStyle.rowIcon, height: AppsStyle.rowIcon)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        }
        .accessibilityLabel("\(rest) more installed apps")
      }
    }
    .fixedSize()
    .buttonStyle(.plain)
  }
}

private struct CatalogHeading: View {
  let title: String
  let destination: AppsDestination

  var body: some View {
    NavigationLink {
      AppsDestinationView(destination: destination)
    } label: {
      HStack(spacing: 6) {
        Text(title)
        Image(systemName: "chevron.right").font(.subheadline.bold())
      }
      .font(.headline)
      .foregroundStyle(.secondary)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(.isHeader)
    .padding(.top, 12)
  }
}
