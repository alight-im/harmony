import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// Paper's Home: favorites, recents and the page tree, with search and the
/// glass bottom bar (PAPER.md, Home; Search).
struct PaperHomeView: View {
  @Bindable var navigation: PaperNavigation
  let library: PaperLibrary
  /// Whether Paper is in a chat's sheet, where the sidebar button does not belong.
  var isInSheet = false
  let onAskAI: (PageRecord?) -> Void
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
        if !recents.isEmpty {
          Section("Recents") {
            PaperRecentsStrip(pages: recents) { navigation.open($0.page) }
              .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
          }
        }
        Section("Pages") {
          if rows.isEmpty, library.isSynced {
            emptyState
          }
          ForEach(rows) { row in
            switch row.content {
            case .page(let page):
              PaperTreeRow(
                page: page, depth: row.depth, library: library, navigation: navigation, showsDisclosure: true,
                onAction: { action = $0 })
            case .empty:
              Text("No pages inside")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.leading, CGFloat(row.depth) * 16 + 30)
            }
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
      .listStyle(.insetGrouped)
    #endif
    .searchable(text: $query, isPresented: $navigation.isSearching, prompt: "Search pages")
    .task(id: query) {
      results = await PaperSearch.results(for: query, in: library.pages)
    }
    .overlay {
      if !library.isSynced, library.pages.isEmpty { ProgressView() }
    }
    .navigationTitle("Paper")
    .toolbar { homeMenu }
    .modifier(SidebarButtonUnlessInSheet(isInSheet: isInSheet))
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if navigation.isCompact {
        PaperBottomBar(
          onSearch: { navigation.isSearching = true },
          onAskAI: { onAskAI(nil) },
          onNewPage: newPage)
      }
    }
    .paperPageActions($action, library: library) { navigation.forget($0) }
  }

  // MARK: Content

  private var favorites: [PageRecord] { library.favorites.compactMap(library.page) }
  private var recents: [PageRecord] { library.recents.compactMap(library.page) }

  /// The tree, flattened: each page at its depth, followed by its children
  /// while it is expanded.
  private var rows: [PaperTreeEntry] {
    var rows: [PaperTreeEntry] = []
    var seen: Set<String> = []
    func walk(_ parent: String?, depth: Int) {
      for page in library.children(of: parent) where seen.insert(page.page).inserted {
        rows.append(PaperTreeEntry(content: .page(page), depth: depth))
        guard navigation.expanded.contains(page.page) else { continue }
        if library.hasChildren(page.page) {
          walk(page.page, depth: depth + 1)
        } else {
          rows.append(PaperTreeEntry(content: .empty(under: page.page), depth: depth + 1))
        }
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
      Menu("More", systemImage: "ellipsis") {
        Button("Expand All", systemImage: "chevron.down") {
          navigation.expanded = Set(library.pages.map(\.page))
        }
        Button("Collapse All", systemImage: "chevron.right") { navigation.expanded = [] }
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

/// One row of the flattened tree.
struct PaperTreeEntry: Identifiable {
  enum Content {
    case page(PageRecord)
    /// "No pages inside" under an expanded page.
    case empty(under: String)
  }

  var content: Content
  var depth: Int

  /// The row's page, for a page row.
  var page: PageRecord? {
    if case .page(let page) = content { return page }
    return nil
  }

  var id: String {
    switch content {
    case .page(let page): page.page
    case .empty(let parent): "empty-\(parent)"
    }
  }
}

/// The sidebar button on Paper's Home on the main surface, not in a sheet.
private struct SidebarButtonUnlessInSheet: ViewModifier {
  let isInSheet: Bool

  func body(content: Content) -> some View {
    if isInSheet { content } else { content.pageSidebarToolbar() }
  }
}
