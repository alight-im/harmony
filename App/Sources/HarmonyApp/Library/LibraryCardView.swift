import HarmonyCore
import HarmonyUI
import SwiftUI

/// A masonry card: image files render a square tile; other files render a
/// titled preview card with a typed badge (PDF highlighted). A tap previews
/// the file; a long press opens the originating conversation.
struct LibraryCardView: View {
  let item: FileRecord
  // Single tap → full-screen preview. Long-press → open the originating chat.
  let onPreview: () -> Void
  let onOpenChat: () -> Void

  private var isTappable: Bool { item.conversation != nil }

  var body: some View {
    Group {
      if item.isImage {
        imageCard
      } else {
        docCard
      }
    }
    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .onTapGesture { onPreview() }
    .onLongPressGesture(minimumDuration: 0.4) {
      if isTappable { onOpenChat() }
    }
  }

  private var imageCard: some View {
    // A fixed SQUARE tile (not unbounded vertical): the image fills the box
    // and is cropped to the square, clipped with rounded corners.
    Color.clear
      .aspectRatio(1, contentMode: .fit)
      .frame(maxWidth: .infinity)
      .overlay {
        AttachmentImageView(file: item.location == nil ? nil : item.file, maxPixels: 600)
      }
      .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .strokeBorder(Color.harmonySurface.opacity(0.5), lineWidth: 2)
      )
  }

  private var docCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(item.filename)
        .font(.body.weight(.semibold))
        .foregroundStyle(.primary)
        .lineLimit(item.isText ? 1 : 3)
        .frame(maxWidth: .infinity, alignment: .leading)
      Spacer(minLength: 0)
      HStack(spacing: 6) {
        Image(systemName: item.libraryIcon)
          .font(.caption)
          .foregroundStyle(item.isPDF ? Color.red : Color.secondary)
        Text(item.typeLabel)
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
    .background(Color.harmonySurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}
