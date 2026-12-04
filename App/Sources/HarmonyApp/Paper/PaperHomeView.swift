import Foundation
import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// Paper's Home: favorites, recents and the page tree, with search and the
/// glass bottom bar (PAPER.md, Home; Search).
struct PaperHomeView: View {
  @Bindable var navigation: PaperNavigation
  let library: PaperLibrary
  /// Whether Paper is in a chat's sheet, where the sidebar button does not belong.
  var isInSheet = false
  @State private var query = ""
  @State private var results: [PaperSearchResult] = []
  @State private var action: PaperPageAction?

  var body: some View {
    List {
      if query.isEmpty {
        if !favorites.isEmpty {
          Section("Favorites") {
            ForEach(favorites) { page in
              PaperTreeRow(
                page: page, depth: 0, library: library, navigation: navigation, showsDisclosure: false,
                onAction: { action = $0 })
            }
          }
        }
        let recents = self.recents
        if !recents.isEmpty {
          Section("Recents") {
            ForEach(recents) { page in
              PaperTreeRow(
                page: page, depth: 0, library: library, navigation: navigation, showsDisclosure: false,
                onAction: { action = $0 })
            }
          }
        }
        Section("Pages") {
          if rows.isEmpty, library.isSynced {
            emptyState
          }
          ForEach(rows) { row in
            PaperTreeRow(
              page: row.page, depth: row.depth, library: library, navigation: navigation, showsDisclosure: true,
              onAction: { action = $0 })
          }
          .dropDestination(for: String.self) { items, index in dropBetween(items, at: index) }
        }
      } else {
        PaperSearchResultsList(results: results, query: query) { result in
          navigation.open(result.page.page, block: result.block)
        }
      }
    }
    #if os(macOS)
      .listStyle(.sidebar)
    #else
      // A plain list, as Notes, Mail and Files list their items: rows and
      // section titles at the system's layout margins, in line with the
      // large title and the search field. The rows have no cards to inset
      // them for, so an inset grouped list only pushed them inward.
      .listStyle(.plain)
    #endif
    .scrollContentBackground(isInSheet ? .hidden : .automatic)
    .searchable(text: $query, isPresented: $navigation.isSearching, prompt: "Search pages")
    .task(id: query) {
      results = await PaperSearch.results(for: query, in: library.pages)
    }
    .overlay {
      if !library.isSynced, library.pages.isEmpty { ProgressView() }
    }
    .navigationTitle("Paper")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.large)
      .toolbar(.visible, for: .bottomBar)
      .toolbar { DefaultToolbarItem(kind: .search, placement: .bottomBar) }
    #endif
    .toolbar { homeMenu }
    .modifier(SidebarButtonUnlessInSheet(isInSheet: isInSheet))
    .safeAreaInset(edge: .bottom, spacing: 0) {
      // Search owns the screen while it is open: the bar slides away and
      // back (PAPER.md, Search).
      VStack(spacing: 0) {
        if navigation.isCompact, !navigation.isSearching {
          // Home is not a page: no Ask AI, only a new page (PAPER.md, Home).
          PaperBottomBar(onNewPage: newPage)
          .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .animation(.snappy, value: navigation.isSearching)
    }
    .paperPageActions($action, library: library) { navigation.forget($0) }
  }

  // MARK: Content

  private var favorites: [PageRecord] { library.favorites.compactMap(library.page) }
  private var recents: [PageRecord] {
    guard library.pages.count > 6 else { return [] }
    return Array(library.recents.lazy.compactMap(library.page).prefix(3))
  }

  /// The tree, flattened: each page at its depth, followed by its children
  /// while it is expanded.
  private var rows: [PaperTreeEntry] {
    var rows: [PaperTreeEntry] = []
    var seen: Set<String> = []
    func walk(_ parent: String?, depth: Int) {
      for page in library.children(of: parent) where seen.insert(page.page).inserted {
        rows.append(PaperTreeEntry(page: page, depth: depth))
        if navigation.expanded.contains(page.page) { walk(page.page, depth: depth + 1) }
      }
    }
    walk(nil, depth: 0)
    return rows
  }

  private var emptyState: some View {
    VStack(spacing: 12) {
      Text("No pages yet").font(.headline)
      Button("New Page", systemImage: "square.and.pencil", action: newPage)
        .buttonStyle(.glassProminent)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 24)
  }

  @ToolbarContentBuilder
  private var homeMenu: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Menu("Sort", systemImage: "arrow.up.arrow.down") {
        Picker("Sort", selection: Bindable(library).sort) {
          ForEach(PaperSort.allCases) { Text($0.title).tag($0) }
        }
      }
    }
    if !navigation.isCompact {
      ToolbarItem(placement: .primaryAction) {
        Button("New Page", systemImage: "square.and.pencil", action: newPage)
      }
    }
  }

  // MARK: Actions

  private func newPage() {
    Task {
      guard let id = await library.createPage() else { return }
      navigation.open(id)
    }
  }

  /// A page dropped between two rows goes there among those siblings
  /// (PAPER.md, Reordering pages); only the manual order has a "there".
  private func dropBetween(_ items: [String], at index: Int) {
    guard library.sort == .manual, let id = items.compactMap(PaperDragItem.pageID(in:)).first else { return }
    let rows = rows
    let before = index < rows.count ? rows[index].page : nil
    let parent = before?.parent.flatMap { library.page($0) != nil ? $0 : nil }
    Task { await library.move(id, inside: parent, before: before?.page) }
  }
}

/// One row of the flattened tree: a page at its depth.
struct PaperTreeEntry: Identifiable {
  var page: PageRecord
  var depth: Int

  var id: String { page.page }
}

/// The sidebar button on Paper's Home on the main surface, not in a sheet.
private struct SidebarButtonUnlessInSheet: ViewModifier {
  let isInSheet: Bool

  func body(content: Content) -> some View {
    if isInSheet { content } else { content.pageSidebarToolbar() }
  }
}
