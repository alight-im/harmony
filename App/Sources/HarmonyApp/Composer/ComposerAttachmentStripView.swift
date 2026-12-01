import SwiftUI

/// The composer's waiting files, in a row above the text field. Each file
/// uploads while its thumbnail is here (``ComposerAttachments/upload(_:through:)``),
/// so removing it cancels its upload.
struct ComposerAttachmentStripView: View {
  let attachments: ComposerAttachments
  @Environment(AppModel.self) private var app
  private let landing = AttachmentLanding.shared

  var body: some View {
    if !attachments.isEmpty {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(attachments.items) { attachment in
            // Concentric with the composer: its 24pt corners less the 8pt inset.
            PendingAttachmentThumbnailView(
              attachment: attachment, cornerRadius: 16, upload: attachments.uploads[attachment.id],
              retry: { attachments.retry(attachment.id) }
            ) {
              withAnimation(.snappy(duration: 0.2)) { attachments.remove(attachment.id) }
            }
            .task(id: "\(attachment.id)#\(attachments.attempts[attachment.id] ?? 0)") {
              await attachments.upload(attachment.id, through: app.files)
            }
            .opacity(landing.incoming.contains(attachment.id) ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
              landing.frames[attachment.id] = $0
            }
          }
        }
      }
      .scrollClipDisabled()
    }
  }
}
