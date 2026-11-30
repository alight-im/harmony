import AlightUI
import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// One group of an App's functions (PLUGIN_ARCHITECTURE.md, The Apps page),
/// read from the server a page at a time as the list scrolls
/// (`harmony-app-functions`), and searched there: a group of hundreds never
/// loads whole.
struct PluginGroupFunctionsView: View {
  let plugin: Plugin
  let group: AppDetails.Group
  let open: (AppsDestination) -> Void
  @Environment(AppModel.self) private var app
  @Environment(\.showBanner) private var showBanner
  @State private var functions: [AppDetails.Function] = []
  @State private var next: String?
  @State private var loading = false
  @State private var search = ""

  var body: some View {
    List {
      ForEach(functions) { function in
        Button {
          open(.pluginGroupFunction(function))
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(function.name).font(AppsStyle.body).foregroundStyle(.primary)
            Text(function.description).font(AppsStyle.rowDetail).foregroundStyle(.secondary).lineLimit(2)
          }
        }
        .onAppear {
          // The last row on screen asks for the next page.
          if function.id == functions.last?.id, next != nil { Task { await load(reset: false) } }
        }
      }
      if loading { ProgressView().frame(maxWidth: .infinity) }
    }
    .searchable(text: $search, prompt: "Search \(title)")
    .task(id: search) { await load(reset: true) }
    .navigationTitle(title)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }

  private var title: String { group.name.split(separator: ".").last.map(String.init) ?? group.name }

  /// Loads the first page (`reset`, for a new search) or the next one.
  private func load(reset: Bool) async {
    guard !loading, reset || next != nil else { return }
    loading = true
    defer { loading = false }
    let query = AppFunctionsQuery(
      app: plugin.id, version: plugin.version, group: group.name, search: search.isEmpty ? nil : search,
      after: reset ? nil : next)
    do {
      // The first answer the server confirmed: a page is read once.
      for try await snapshot in app.connection.appFunctions(query) where snapshot.isSynced {
        functions = reset ? snapshot.value.functions : functions + snapshot.value.functions
        next = snapshot.value.next
        break
      }
    } catch is CancellationError {
      // A newer search replaced this one; it loads its own page.
      return
    } catch {
      showBanner(.error("Couldn't load \(title)'s functions: \(error.localizedDescription)"))
    }
  }
}
