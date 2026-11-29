import HarmonyCore
import HarmonyClient
import HarmonyUI
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The one way Harmony shows a picture whole, wherever it was tapped: the
/// picture on the app's background, Close at the leading edge, Download (into Photos) and,
/// for a Library picture, a "…" menu with Find in Chat. Presented with
/// ``SwiftUI/View/imageViewer(_:in:findInChat:)``, it zooms out of the
/// thumbnail and back into it with the system's zoom transition, whose swipe
/// closes it (``ImageViewerPresenter``). Pinch or double-tap to zoom in.
struct ImageViewer: View {
  let image: ViewedImage
  /// Opens the conversation the picture was shared in; nil hides the menu.
  var findInChat: ((String) -> Void)?
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var zoom: CGFloat = 1
  @State private var settledZoom: CGFloat = 1
  @State private var offset: CGSize = .zero
  @State private var settledOffset: CGSize = .zero
  @State private var isSaving = false
  @State private var failure: String?
  @State private var saved = 0

  var body: some View {
    NavigationStack {
      picture
        .scaleEffect(zoom)
        .offset(offset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // In the app's own appearance, as Photos: forcing dark here
        // (`preferredColorScheme`) turned the whole window dark while the
        // viewer was up, so the app flashed black behind it.
        .background(.background)
        .ignoresSafeArea()
        .gesture(magnify)
        // Zoomed in, a drag moves around the picture; at rest the system's
        // zoom transition owns the swipe that closes it.
        .simultaneousGesture(zoom > 1 ? pan : nil)
        .onTapGesture(count: 2) { toggleZoom() }
        .navigationTitle(image.filename)
        #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
          .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        .toolbar { toolbar }
    }
    .sensoryFeedback(.success, trigger: saved)
    .errorBanner(failure)
  }

  @ViewBuilder private var picture: some View {
    switch image.content {
    case .stored(let file):
      AttachmentImageView(file: file, maxPixels: 2400, contentMode: .fit)
    case .picture(let cgImage):
      Image(decorative: cgImage, scale: 1).resizable().scaledToFit()
    }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
      Button("Close", systemImage: "xmark") { dismiss() }
    }
    ToolbarItemGroup(placement: .primaryAction) {
      Button("Download", systemImage: "arrow.down.to.line") { Task { await download() } }
        .disabled(isSaving)
      if let conversation = image.conversation, let findInChat {
        Menu("More", systemImage: "ellipsis") {
          Button("Find in Chat", systemImage: "bubble.left.and.text.bubble.right") {
            dismiss()
            findInChat(conversation)
          }
        }
      }
    }
  }

  // MARK: Zoom

  private var magnify: some Gesture {
    MagnifyGesture()
      .onChanged { zoom = max(1, settledZoom * $0.magnification) }
      .onEnded { _ in
        settledZoom = zoom
        if zoom <= 1 { resetZoom() }
      }
  }

  private var pan: some Gesture {
    DragGesture()
      .onChanged {
        offset = CGSize(
          width: settledOffset.width + $0.translation.width, height: settledOffset.height + $0.translation.height)
      }
      .onEnded { _ in settledOffset = offset }
  }

  private func toggleZoom() {
    withAnimation(.snappy) {
      if zoom > 1 {
        resetZoom()
      } else {
        zoom = 2.5
        settledZoom = 2.5
      }
    }
  }

  private func resetZoom() {
    zoom = 1
    settledZoom = 1
    offset = .zero
    settledOffset = .zero
  }

  // MARK: Download

  /// Saves the picture's own bytes into Photos.
  private func download() async {
    isSaving = true
    defer { isSaving = false }
    do {
      try await PhotoLibrarySaver.save(try await bytes())
      saved += 1
    } catch {
      failure = "Couldn't save \(image.filename) to Photos: \(error.localizedDescription)"
    }
  }

  /// The picture as stored, or a device picture encoded as PNG.
  private func bytes() async throws -> Data {
    switch image.content {
    case .stored(let file):
      guard let files = app.files else { throw ImageViewerFailure.noFileStore }
      return try await files.data(for: file)
    case .picture(let cgImage):
      let output = NSMutableData()
      guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
      else { throw ImageViewerFailure.encoding }
      CGImageDestinationAddImage(destination, cgImage, nil)
      guard CGImageDestinationFinalize(destination) else { throw ImageViewerFailure.encoding }
      return output as Data
    }
  }
}

/// Why the viewer could not get a picture's bytes.
enum ImageViewerFailure: Error, LocalizedError {
  case noFileStore
  case encoding

  var errorDescription: String? {
    switch self {
    case .noFileStore: "this device has no connection to the server's file store"
    case .encoding: "the picture couldn't be encoded"
    }
  }
}
