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

  private var pages: [AttachmentRecord] {
    attachments.filter { $0.paperPage != nil }
  }

  private var others: [AttachmentRecord] {
    attachments.filter { !$0.isImage && $0.paperPage == nil }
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
      // A page shows as a link card to it, never as its XML (PAPER.md,
      // Pages in chats).
      ForEach(pages) { attachment in
        if let page = attachment.paperPage {
          PaperPageCard(page: page, fallbackTitle: PaperPageAttachment.title(inFilename: attachment.filename))
        }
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
  @Environment(SendFlight.self) private var flight: SendFlight?

  var body: some View {
    AttachmentImageView(file: attachment.location == nil ? nil : attachment.attachment, maxPixels: side * 3)
    .frame(width: side, height: side)
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    // A just-sent picture flies in from the composer; its tile waits for it.
    .opacity(flight?.hidesImage(attachment.attachment) == true ? 0 : 1)
    .onGeometryChange(for: CGRect.self) {
      #if os(iOS)
        $0.frame(in: .named(SendFlight.contentSpaceName))
      #else
        $0.frame(in: .global)
      #endif
    } action: { tile in
      flight?.reportImage(attachment.attachment, tile)
    }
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
