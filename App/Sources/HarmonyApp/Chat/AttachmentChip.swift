import HarmonyCore
import HarmonyUI
import SwiftUI

/// A sent attachment as a small pill: its kind's icon and its file name.
/// A tap previews the file when its bytes are stored.
struct AttachmentChip: View {
  var attachment: AttachmentRecord
  @State private var previewing = false

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: symbol)
        .foregroundStyle(.secondary)
      Text(attachment.filename)
        .lineLimit(1)
        .truncationMode(.middle)
    }
    .font(.subheadline)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(Color.harmonySurface, in: Capsule())
    .contentShape(Capsule())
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

  private var symbol: String {
    switch attachment.kind {
    case .image: "photo"
    case .code: "chevron.left.forwardslash.chevron.right"
    case .link: "link"
    case .file: "doc"
    }
  }
}
