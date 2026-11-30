import AlightUI
import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The Library (docs/LIBRARY.md): everything the account stored across its
/// chats, the way Photos and Files show theirs. Photos is an edge-to-edge
/// grid of square pictures that open in the shared image viewer; Files is a
/// list of documents with their type, size and date; Artifacts are the
/// things Harmony built. Newest first everywhere, with search by name.
struct LibraryScreen: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    LibraryContent(library: app.library)
      .errorBanner(app.library.failure.map { "Couldn't load the library: \($0.localizedDescription)" })
  }
}

/// The Library page, built around one ``LibraryModel``.
private struct LibraryContent: View {
  @Environment(AppModel.self) private var app
  @Environment(\.showBanner) private var showBanner
  /// The account's library, which ``AppModel`` keeps subscribed.
  let library: LibraryModel
  @State private var section: LibrarySection = .photos
  @State private var query = ""
  @State private var previewItem: FileRecord?
  @State private var openArtifact: ArtifactView?
  /// A picture shown whole in the shared viewer, zoomed out of its tile.
  @State private var viewedImage: ViewedImage?
  @Namespace private var imageZoom

  /// The Library's three parts, picked under the title.
  enum LibrarySection: String, CaseIterable, Identifiable {
    case photos = "Photos"
    case files = "Files"
    case artifacts = "Artifacts"
    var id: String { rawValue }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Picker("Section", selection: $section) {
            ForEach(LibrarySection.allCases) { Text($0.rawValue).tag($0) }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .padding(.horizontal, 16)

          switch section {
          case .photos: photos
          case .files: files
          case .artifacts: artifacts.padding(.horizontal, 16)
          }
        }
        .padding(.bottom, 24)
      }
      .navigationTitle("Library")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
      #endif
      .harmonyPageSearchable(text: $query, prompt: "Search \(section.rawValue)")
      .pageSidebarToolbar()
    }
    .imageViewer($viewedImage, in: imageZoom) { conversation in open(conversation: conversation) }
    #if os(iOS)
      .fullScreenCover(item: $previewItem) { item in
        FilePreviewView(file: item.file, filename: item.filename, mimeType: item.mimeType, size: item.size)
      }
      .fullScreenCover(item: $openArtifact) { ArtifactViewerView(artifact: $0) }
    #else
      .sheet(item: $previewItem) { item in
        FilePreviewView(file: item.file, filename: item.filename, mimeType: item.mimeType, size: item.size)
      }
      .sheet(item: $openArtifact) { ArtifactViewerView(artifact: $0).frame(minWidth: 640, minHeight: 480) }
    #endif
  }

  // MARK: Photos

  /// Square tiles, edge to edge, a point apart, as Photos lays out a
  /// library: three across on a phone, more as the width allows.
  private var photoColumns: [GridItem] {
    [GridItem(.adaptive(minimum: 110, maximum: 200), spacing: 2)]
  }

  @ViewBuilder private var photos: some View {
    let pictures = matching(library.files.filter(\.isImage))
    if pictures.isEmpty {
      placeholder(
        title: "No Photos Yet", systemImage: "photo.on.rectangle",
        detail: "Pictures you share in chats and the images Harmony makes show up here.")
    } else {
      LazyVGrid(columns: photoColumns, spacing: 2) {
        ForEach(pictures) { item in
          LibraryPhotoTile(item: item) {
            guard item.location != nil else { return }
            viewedImage = .stored(item.file, filename: item.filename, conversation: item.conversation)
          } onFindInChat: {
            open(item)
          }
          .imageViewerSource(item.file, in: imageZoom)
        }
      }
    }
  }

  // MARK: Files

  @ViewBuilder private var files: some View {
    let documents = matching(library.files.filter { !$0.isImage })
    if documents.isEmpty {
      placeholder(
        title: "No Files Yet", systemImage: "doc.on.doc",
        detail: "PDFs, documents and other files you share in chats show up here.")
    } else {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(documents) { item in
          LibraryFileRow(item: item) { previewItem = item } onFindInChat: { open(item) }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
          Divider().padding(.leading, 64)
        }
      }
    }
  }

  // MARK: Artifacts

  /// The account's artifacts, most recently updated first; one opens in the viewer.
  @ViewBuilder private var artifacts: some View {
    let records = library.artifacts.filter { SearchQuery(query).isEmpty || SearchQuery(query).matches($0.title) }
    if !library.isSynced && library.artifacts.isEmpty && library.failure == nil {
      LoadingStateView(title: "Loading artifacts")
        .frame(maxWidth: .infinity, minHeight: 260)
    } else if records.isEmpty {
      placeholder(
        title: "No Artifacts Yet", systemImage: "doc.richtext",
        detail: "Apps, documents and diagrams Harmony builds for you show up here.")
    } else {
      LazyVStack(spacing: 10) {
        ForEach(records) { record in
          let artifact = ArtifactView(record)
          ArtifactCardView(artifact: artifact) { openArtifact = artifact }
        }
      }
    }
  }

  // MARK: Shared

  /// `files` whose name matches the search, all of them without one.
  private func matching(_ files: [FileRecord]) -> [FileRecord] {
    let search = SearchQuery(query)
    guard !search.isEmpty else { return files }
    return files.filter { search.matches($0.filename) }
  }

  /// What an empty part shows: loading until the library has synced, the
  /// search's own message while searching, else why it is empty.
  @ViewBuilder
  private func placeholder(title: String, systemImage: String, detail: String) -> some View {
    if !library.isSynced && library.files.isEmpty && library.failure == nil {
      LoadingStateView(title: "Loading library")
        .frame(maxWidth: .infinity, minHeight: 260)
    } else if !SearchQuery(query).isEmpty {
      ContentUnavailableView.search(text: query).centeredInPage()
    } else {
      ContentUnavailableView(title, systemImage: systemImage, description: Text(detail)).centeredInPage()
    }
  }

  /// Opens the conversation `item` was added in. The chat opens at its end:
  /// a route cannot name a message to scroll to.
  private func open(_ item: FileRecord) {
    guard let conversation = item.conversation else { return }
    open(conversation: conversation)
  }

  /// Opens the conversation `conversation` in its kind's tab (a chat in
  /// Chat, Work in Work), in its project when it has one. The loaded list
  /// holds only its first page, so a conversation it lacks is looked up:
  /// guessing the tab sent chats to Work.
  private func open(conversation: String) {
    if let known = app.list.conversations.first(where: { $0.conversation == conversation }) {
      app.show(conversation: conversation, project: known.project, kind: known.kind)
      return
    }
    Task {
      do {
        for try await snapshot in app.connection.conversation(conversation) where snapshot.isSynced {
          app.show(conversation: conversation, project: snapshot.value?.project, kind: snapshot.value?.kind)
          return
        }
      } catch {
        showBanner(.error("Couldn't open the chat: \(error.localizedDescription)"))
      }
    }
  }
}
