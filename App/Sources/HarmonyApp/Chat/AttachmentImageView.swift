import HarmonyClient
import AlightUIOutsiderUI
import SwiftUI
import Logging

/// A stored picture, loaded through the app's ``FileTransfer`` and decoded
/// off the main actor at the size it is shown. Fills its frame; shows a
/// spinner while loading and the photo glyph when there is nothing to show.
struct AttachmentImageView: View {
  /// The file id; nil when the bytes were never stored.
  let file: String?
  /// The longer side to decode at, in pixels.
  var maxPixels: CGFloat = 480
  var contentMode: ContentMode = .fill
  @Environment(AppModel.self) private var app
  @State private var image: CGImage?
  @State private var failed = false

  /// The picture to draw: this view's, or one decoded earlier at this size,
  /// so a page shown again draws its pictures at once.
  private var shown: CGImage? {
    image ?? file.flatMap { app.decodedImages.image(file: $0, maxPixels: maxPixels) }
  }

  var body: some View {
    ZStack {
      if let image = shown {
        Image(decorative: image, scale: 1)
          .resizable()
          .aspectRatio(contentMode: contentMode)
      } else {
        Color.alightRaised
        if failed || file == nil {
          Image(systemName: "photo").font(.title3).foregroundStyle(.secondary)
        } else {
          ProgressView()
        }
      }
    }
    .task(id: file) { await load() }
    .onDisappear { image = nil }
  }

  private func load() async {
    failed = false
    image = nil
    guard !Task.isCancelled, let file, let files = app.files else { return }
    if let cached = app.decodedImages.image(file: file, maxPixels: maxPixels) {
      image = cached
      return
    }
    do {
      let data = try await files.data(for: file)
      guard !Task.isCancelled else { return }
      let decoded = await AttachmentImageDecoder.image(from: data, maxPixels: maxPixels)
      guard !Task.isCancelled else { return }
      image = decoded
      if let image { app.decodedImages.insert(image, file: file, maxPixels: maxPixels) }
      failed = image == nil
    } catch {
      if !Task.isCancelled {
        Logger(label: "harmony.attachments").warning("attachment image not loaded", metadata: ["error": "\(error)"])
        failed = true
      }
    }
  }
}
