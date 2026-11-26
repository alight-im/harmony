import SwiftUI

/// The composer's waiting files, in a row above the text field.
struct ComposerAttachmentStripView: View {
  let attachments: ComposerAttachments
  private let landing = AttachmentLanding.shared

  var body: some View {
    if !attachments.isEmpty {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(attachments.items) { attachment in
            // Concentric with the composer: its 24pt corners less the 8pt inset.
            PendingAttachmentThumbnailView(attachment: attachment, cornerRadius: 16) {
              withAnimation(.snappy(duration: 0.2)) { attachments.remove(attachment.id) }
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
