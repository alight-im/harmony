import HarmonyCore
import SwiftUI

/// Horizontal carousel of square image tiles shown above a message. Other
/// attachments keep the pill treatment in a column below the images.
struct AttachmentCarouselView: View {
  var attachments: [AttachmentRecord]
  var side: CGFloat = 120
  var alignment: HorizontalAlignment = .trailing

  private var images: [AttachmentRecord] {
    attachments.filter(\.isImage)
  }

  private var others: [AttachmentRecord] {
    attachments.filter { !$0.isImage }
  }

  var body: some View {
    VStack(alignment: alignment, spacing: 8) {
      if !images.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(images) { attachment in
              AttachmentTile(attachment: attachment, side: side)
            }
          }
        }
        .scrollBounceBehavior(.basedOnSize)
        // A horizontal ScrollView pins its content to the leading edge, so
        // anchor to match the carousel's alignment.
        .defaultScrollAnchor(alignment == .trailing ? .trailing : .leading)
      }
      ForEach(others) { attachment in
        AttachmentChip(attachment: attachment)
      }
    }
  }
}

extension AttachmentRecord {
  /// Whether the attachment is a picture.
  var isImage: Bool { kind == .image || mimeType.hasPrefix("image/") }
}

/// A square, rounded image attachment; a tap shows it whole.
private struct AttachmentTile: View {
  var attachment: AttachmentRecord
  var side: CGFloat
  @State private var previewing = false

  var body: some View {
    AttachmentImageView(file: attachment.location == nil ? nil : attachment.attachment, maxPixels: side * 3)
    .frame(width: side, height: side)
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .accessibilityLabel(attachment.filename)
    .onTapGesture { if attachment.location != nil { previewing = true } }
    #if os(iOS)
      .fullScreenCover(isPresented: $previewing) { preview }
    #else
      .sheet(isPresented: $previewing) { preview.frame(minWidth: 640, minHeight: 480) }
    #endif
  }

  private var preview: some View {
    FilePreviewView(
      file: attachment.attachment, filename: attachment.filename, mimeType: attachment.mimeType,
      size: Int64(attachment.size))
  }
}
