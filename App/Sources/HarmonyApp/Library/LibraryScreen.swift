import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The Library: every file the account stored across its chats, newest
/// first. Images show a tile; other files show a typed icon. Files that carry
/// a conversation backlink open that conversation on a long press.
struct LibraryScreen: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    LibraryContent(library: app.library)
  }
}

/// The Library page, built around one ``LibraryModel``.
private struct LibraryContent: View {
  @Environment(AppModel.self) private var app
  /// The account's library, which ``AppModel`` keeps subscribed.
  let library: LibraryModel
  @State private var section: LibrarySection = .files
  @State private var previewItem: FileRecord?
  @State private var openArtifact: ArtifactView?
  /// Counts retries; `.task(id:)` below subscribes again for each one after
  /// the account's own subscription failed.
  @State private var attempts = 0

  enum LibrarySection: String, CaseIterable, Identifiable {
    case files = "Files"
    case artifacts = "Artifacts"
    var id: String { rawValue }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          Picker("Section", selection: $section) {
            ForEach(LibrarySection.allCases) { Text($0.rawValue).tag($0) }
          }
          .pickerStyle(.segmented)
          .labelsHidden()

          if section == .files {
            content
          } else {
            artifactContent
          }
        }
        .padding(.horizontal, 16)
      }
      .navigationTitle("Library")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
      #endif
      .pageSidebarToolbar()
    }
    .task(id: attempts) {
      guard attempts > 0 else { return }
      library.dismissFailure()
      await library.run()
    }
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

  private var items: [FileRecord] { library.files }

  /// The account's artifacts, most recently updated first; one opens in the viewer.
  @ViewBuilder
  private var artifactContent: some View {
    if !library.isSynced && library.artifacts.isEmpty && library.failure == nil {
      LoadingStateView(title: "Loading artifacts")
        .frame(maxWidth: .infinity, minHeight: 260)
    } else if library.artifacts.isEmpty {
      ContentUnavailableView(
        "No Artifacts Yet", systemImage: "doc.richtext",
        description: Text("Apps, documents and diagrams Harmony builds for you show up here."))
        .centeredInPage()
    } else {
      LazyVStack(spacing: 10) {
        ForEach(library.artifacts) { record in
          let artifact = ArtifactView(record)
          ArtifactCardView(artifact: artifact) { openArtifact = artifact }
        }
      }
    }
  }

  @ViewBuilder
  private var content: some View {
    if !library.isSynced && items.isEmpty && library.failure == nil {
      LoadingStateView(title: "Loading library")
        .frame(maxWidth: .infinity, minHeight: 260)
    } else if library.failure != nil, items.isEmpty {
      ErrorStateView(message: "Couldn't load the library.") {
        attempts += 1
      }
      .frame(maxWidth: .infinity, minHeight: 260)
    } else if items.isEmpty {
      emptyState
    } else {
      fileList
    }
  }

  private var emptyState: some View {
    ContentUnavailableView(
      "No Files Yet", systemImage: "books.vertical",
      description: Text("Images and files you share in chats show up here."))
      .centeredInPage()
  }

  // MARK: Layout

  // Two equal columns with identical horizontal and vertical gaps (uniform
  // square tiles), so the grid spacing matches in both directions.
  private let gridSpacing: CGFloat = 12
  private var gridColumns: [GridItem] {
    [GridItem(.flexible(), spacing: gridSpacing), GridItem(.flexible(), spacing: gridSpacing)]
  }

  private var fileList: some View {
    VStack(spacing: 0) {
      LazyVGrid(columns: gridColumns, spacing: gridSpacing) {
        ForEach(items) { item in
          LibraryCardView(
            item: item,
            onPreview: { previewItem = item },
            onOpenChat: { open(item) }
          )
        }
      }
    }
    .padding(.bottom, 24)
  }

  /// Opens the conversation `item` was added in. The chat opens at its end:
  /// a route cannot name a message to scroll to.
  private func open(_ item: FileRecord) {
    guard let conversation = item.conversation else { return }
    app.route = .conversation(id: conversation, project: app.list.conversations.first { $0.conversation == conversation }?.project)
  }
}
