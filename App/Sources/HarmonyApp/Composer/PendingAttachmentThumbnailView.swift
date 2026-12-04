import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// A waiting file as a square tile with a remove button: the picture for a
/// photo, the opening lines for text, else its icon and name. While the file
/// uploads the tile is dimmed under a spinner; a failed upload shows a retry
/// button instead.
struct PendingAttachmentThumbnailView: View {
  let attachment: PendingAttachment
  var side: CGFloat = 72
  var cornerRadius: CGFloat = 12
  /// The file's upload; nil for a stored file or one not started yet.
  var upload: AttachmentUploadState?
  var retry: () -> Void = {}
  let remove: () -> Void
  @State private var image: CGImage?

  var body: some View {
    ZStack(alignment: .topTrailing) {
      tile
        .frame(width: attachment.paperPage != nil ? side * 1.4 : attachment.isText ? side * 1.6 : side, height: attachment.paperPage != nil ? side * 1.4 : side)
        .overlay { uploadOverlay }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.easeOut(duration: 0.2), value: upload)
      Button(action: remove) {
        Image(systemName: "xmark.circle.fill")
          .font(.system(size: 27, weight: .medium))
          .symbolRenderingMode(.palette)
          .foregroundStyle(.white, .black.opacity(0.72))
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .offset(x: 4, y: -4)
      .accessibilityLabel("Remove \(attachment.filename)")
    }
    .task(id: attachment.id) {
      guard attachment.isImage, attachment.stored == nil else { return }
      image = await AttachmentImageDecoder.image(from: attachment.data, maxPixels: side * 3)
    }
  }

  /// The upload's state over the tile: a spinner until it is stored, a
  /// retry button when it failed, nothing once it is in.
  @ViewBuilder private var uploadOverlay: some View {
    switch upload {
    case .failed(let error):
      ZStack {
        Color.black.opacity(0.45)
        Button(action: retry) {
          Image(systemName: "arrow.clockwise")
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Retry uploading \(attachment.filename)")
        .accessibilityHint(error)
      }
    case .uploaded:
      EmptyView()
    case .uploading:
      ZStack {
        Color.black.opacity(0.3)
        ProgressView()
          .tint(.white)
          .accessibilityLabel("Uploading \(attachment.filename)")
      }
    case nil:
      if attachment.stored == nil {
        Color.black.opacity(0.3)
      }
    }
  }

  @ViewBuilder private var tile: some View {
    if let page = attachment.paperPage {
      // A page waits as the card it will be in the chat (PAPER.md, Pages
      // in chats), not as its XML.
      PaperPageCard(
        page: page, fallbackTitle: PaperPageAttachment.title(inFilename: attachment.filename), width: side * 1.4,
        height: side * 1.4, opens: false)
    } else if attachment.isImage, attachment.stored != nil {
      AttachmentImageView(file: attachment.id, maxPixels: side * 3)
    } else if let image {
      Image(decorative: image, scale: 1).resizable().scaledToFill()
    } else if attachment.isImage {
      Color.alightRaised
    } else if attachment.isText {
      textTile
    } else {
      fileTile
    }
  }

  private var textTile: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(String(decoding: attachment.data.prefix(400), as: UTF8.self))
        .font(.system(size: 8))
        .foregroundStyle(.secondary)
        .lineLimit(4)
        .frame(maxWidth: .infinity, alignment: .topLeading)
      Spacer(minLength: 0)
      Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.size), countStyle: .file))
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .alightSurface(.page, in: Capsule())
    }
    .padding(8)
    .alightSurface(.raised)
  }

  private var fileTile: some View {
    ZStack {
      Color.alightRaised
      VStack(spacing: 4) {
        Image(systemName: attachment.kind == .code ? "chevron.left.forwardslash.chevron.right" : "doc")
          .font(.title3)
          .foregroundStyle(.secondary)
        Text(attachment.filename)
          .font(.caption2)
          .lineLimit(1)
          .foregroundStyle(.secondary)
          .padding(.horizontal, 6)
      }
    }
  }
}
