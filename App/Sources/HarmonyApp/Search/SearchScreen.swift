import HarmonyClient
import HarmonyCore
import Logging
import SwiftUI

/// Search over everything, full screen: chats by title and by what was said
/// in them (the server's message index, docs/DATA.md, Search), and stored
/// files by name. The field sits at the bottom, focused on open; the scopes
/// sit at the top. With nothing typed it lists the latest chats.
struct SearchScreen: View {
  var onOpen: (PendingNavigation) -> Void
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  @State private var scope = SearchScope.all
  /// The server's message matches for `query`, once they arrive.
  @State private var messageHits: [MessageSearchHit] = []
  @State private var searching = false
  @FocusState private var fieldFocused: Bool

  /// How long typing must pause before the server is asked.
  private static let pause: Duration = .milliseconds(150)

  var body: some View {
    NavigationStack {
      List {
        ForEach(results) { result in
          Button {
            onOpen(result.destination)
          } label: {
            SearchResultRow(result: result, words: SearchTerms.words(in: trimmed))
          }
          .tint(.primary)
          .listRowSeparator(.hidden)
          .warmsConversation(result.conversation)
        }
      }
      .listStyle(.plain)
      .warmConversationOrder(results.compactMap(\.conversation))
      .overlay { emptyState }
      .safeAreaInset(edge: .top, spacing: 0) { scopes }
      .searchable(text: $query, prompt: "Search")
      .searchFocused($fieldFocused)
      .toolbar {
        #if os(iOS)
          DefaultToolbarItem(kind: .search, placement: .bottomBar)
          ToolbarSpacer(.fixed, placement: .bottomBar)
          ToolbarItem(placement: .bottomBar) {
            Button("Close", systemImage: "xmark") { dismiss() }
          }
        #else
          ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { dismiss() }
          }
        #endif
      }
      #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
      #endif
    }
    .onAppear { fieldFocused = true }
    .task(id: query) { await searchMessages() }
  }

  // MARK: Scopes

  /// The scopes as one row of text with a capsule that slides to the chosen
  /// one.
  private var scopes: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 4) {
        ForEach(SearchScope.allCases) { option in
          let selected = option == scope
          Text(option.rawValue)
            .font(.body.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? .primary : .secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background {
              if selected {
                Capsule().fill(.fill.secondary).matchedGeometryEffect(id: "scope", in: scopeSpace)
              }
            }
            .contentShape(Capsule())
            .onTapGesture { withAnimation(.snappy(duration: 0.28)) { scope = option } }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 6)
    }
    .scrollIndicators(.hidden)
  }

  @Namespace private var scopeSpace

  // MARK: Results

  private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Title matches first, then message matches from other chats, then
  /// files; or the latest chats when nothing is typed.
  private var results: [SearchResult] {
    let conversations = app.list.sections.pinned + app.list.sections.recent
    guard !trimmed.isEmpty else {
      return scope.includes(.chat) ? conversations.prefix(30).map(SearchResult.init(conversation:)) : []
    }
    let words = SearchTerms.words(in: trimmed)
    func matches(_ text: String) -> Bool {
      let folded = SearchTerms.fold(text)
      return words.allSatisfy { folded.contains($0) }
    }
    var found: [SearchResult] = []
    if scope.includes(.chat) {
      let titled = conversations.filter { matches($0.title) }
      found += titled.map(SearchResult.init(conversation:))
      let titledIDs = Set(titled.map(\.conversation))
      var seen = Set<String>()
      found += messageHits
        .filter { !titledIDs.contains($0.conversation) && seen.insert($0.conversation).inserted }
        .map(SearchResult.init(hit:))
    }
    found += app.library.files
      .filter { matches($0.filename) }
      .map(SearchResult.init(file:))
      .filter { scope.includes($0.kind) }
    return found
  }

  @ViewBuilder
  private var emptyState: some View {
    if let failure, results.isEmpty {
      ContentUnavailableView("Search failed", systemImage: "exclamationmark.magnifyingglass", description: Text(failure))
    } else if results.isEmpty {
      if trimmed.isEmpty {
        ContentUnavailableView("Search chats and files", systemImage: "magnifyingglass")
      } else if searching {
        ProgressView().controlSize(.large)
      } else {
        ContentUnavailableView.search(text: trimmed)
      }
    }
  }

  /// Follows the server's matches for the current text until it changes.
  private func searchMessages() async {
    let text = query
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      messageHits = []
      searching = false
      return
    }
    searching = true
    failure = nil
    do {
      try await Task.sleep(for: Self.pause)
      for try await snapshot in app.connection.search(text) {
        messageHits = snapshot.value.hits
        if snapshot.isSynced { searching = false }
      }
    } catch is CancellationError {
      // The text changed or the screen closed: the next search takes over.
      return
    } catch {
      searching = false
      failure = error.localizedDescription
      Self.logger.error("search failed", metadata: ["error": "\(error)"])
    }
  }

  /// Why the last search failed, shown instead of results.
  @State private var failure: String?
  private static let logger = Logger(label: "harmony.search")
}
