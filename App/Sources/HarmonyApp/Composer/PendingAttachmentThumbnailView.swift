import HarmonyCore
import HarmonyUI
import SwiftUI

/// A waiting file as a square tile with a remove button: the picture for a
/// photo, the opening lines for text, else its icon and name.
struct PendingAttachmentThumbnailView: View {
  let attachment: PendingAttachment
  var side: CGFloat = 72
  var cornerRadius: CGFloat = 12
  let remove: () -> Void
  @State private var image: CGImage?

  var body: some View {
    ZStack(alignment: .topTrailing) {
      tile
        .frame(width: attachment.isText ? side * 1.6 : side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
      Button(action: remove) {
        Image(systemName: "xmark.circle.fill")
          .font(.body)
          .symbolRenderingMode(.palette)
          .foregroundStyle(.white, .black.opacity(0.55))
      }
      .buttonStyle(.plain)
      .padding(4)
      .accessibilityLabel("Remove \(attachment.filename)")
    }
    .task(id: attachment.id) {
      guard attachment.isImage, attachment.stored == nil else { return }
      image = await AttachmentImageDecoder.image(from: attachment.data, maxPixels: side * 3)
    }
  }

  @ViewBuilder private var tile: some View {
    if attachment.isImage, attachment.stored != nil {
      AttachmentImageView(file: attachment.id, maxPixels: side * 3)
    } else if let image {
      Image(decorative: image, scale: 1).resizable().scaledToFill()
    } else if attachment.isImage {
      Color.harmonySurface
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
        .background(Color.harmonySystemBackground, in: Capsule())
    }
    .padding(8)
    .background(Color.harmonySurface)
  }

  private var fileTile: some View {
    ZStack {
      Color.harmonySurface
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
