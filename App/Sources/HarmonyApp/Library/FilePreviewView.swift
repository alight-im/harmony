import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI
import AVKit

/// A stored file shown whole: a picture fitted to the screen, text in full,
/// a PDF paged, and anything else as its icon with a share button.
struct FilePreviewView: View {
  let file: String
  let filename: String
  let mimeType: String
  let size: Int64
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var data: Data?
  @State private var failure: String?

  private var isImage: Bool { mimeType.hasPrefix("image/") }
  private var isPDF: Bool { mimeType.contains("pdf") }
  private var isText: Bool {
    if mimeType.hasPrefix("text/") || mimeType.contains("json") || mimeType.contains("xml") { return true }
    let ext = (filename as NSString).pathExtension.lowercased()
    return ["txt", "md", "markdown", "csv", "log", "json", "yaml", "yml", "swift", "py", "js", "ts", "rs"].contains(ext)
  }

  var body: some View {
    NavigationStack {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alightSurface(isImage ? .tinted(.black) : .page)
        .navigationTitle(filename)
        #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
              .accessibilityLabel("Close")
          }
          if let shareURL {
            ToolbarItem(placement: .primaryAction) {
              ShareLink(item: shareURL) { Image(systemName: "square.and.arrow.up") }
            }
          }
        }
    }
    .task(id: file) { await load() }
    .errorBanner(failure.map { "Couldn't open \(filename): \($0)" })
  }

  @ViewBuilder private var content: some View {
    if isImage {
      AttachmentImageView(file: file, maxPixels: 2400, contentMode: .fit)
    } else if failure != nil {
      unavailable("No preview")
    } else if let data {
      if (mimeType.hasPrefix("video/") || mimeType.hasPrefix("audio/")), let url = shareURL {
        HarmonyMediaPlayer(url: url)
      } else if isPDF {
        PDFDocumentView(data: data)
      } else if isText {
        ScrollView {
          Text(String(decoding: data.prefix(400_000), as: UTF8.self))
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
      } else {
        unavailable(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
      }
    } else {
      ProgressView()
    }
  }

  private func unavailable(_ detail: String) -> some View {
    VStack(spacing: 12) {
      Image(systemName: isPDF ? "doc.richtext" : "doc").font(.system(size: 56)).foregroundStyle(.secondary)
      Text(filename).font(.headline).multilineTextAlignment(.center)
      Text(detail).font(.caption).foregroundStyle(.secondary)
    }
    .padding(32)
  }

  /// The file written under its own name for sharing, once loaded.
  private var shareURL: URL? {
    guard data != nil else { return nil }
    return FileManager.default.temporaryDirectory.appending(path: "Harmony Share/\(file)/\(filename)")
  }

  private func load() async {
    guard let files = app.files else {
      failure = "Not connected to a server."
      return
    }
    do {
      let loaded = try await files.data(for: file)
      let url = FileManager.default.temporaryDirectory.appending(path: "Harmony Share/\(file)/\(filename)")
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try loaded.write(to: url, options: .atomic)
      data = loaded
    } catch {
      if !Task.isCancelled { failure = "Couldn't load the file: \(explain(error))" }
    }
  }
}

private struct HarmonyMediaPlayer: View {
  let url: URL
  @State private var player: AVPlayer?

  var body: some View {
    VideoPlayer(player: player)
      .onAppear { player = AVPlayer(url: url) }
      .onDisappear {
        player?.pause()
        player = nil
      }
  }
}
