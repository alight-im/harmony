import Foundation
import HarmonyCore

/// A file waiting in the composer: new bytes to upload when the message is
/// sent, or a file already stored (picked from the Library) that is attached
/// as it is.
struct PendingAttachment: Identifiable, Equatable, Sendable {
  /// The file id the bytes are stored under.
  let id: String
  var filename: String
  var mimeType: String
  var kind: AttachmentKind
  /// The bytes to upload; empty for a stored file.
  var data: Data
  /// The stored file this reattaches, or nil for new bytes.
  var stored: AttachmentRecord?

  init(id: String = UUID().uuidString.lowercased(), filename: String, mimeType: String, kind: AttachmentKind, data: Data) {
    self.id = id
    self.filename = filename
    self.mimeType = mimeType
    self.kind = kind
    self.data = data
  }

  init(stored record: AttachmentRecord) {
    self.init(id: record.attachment, filename: record.filename, mimeType: record.mimeType, kind: record.kind, data: Data())
    stored = record
  }

  var size: Int { stored?.size ?? data.count }
  var isImage: Bool { kind == .image || mimeType.hasPrefix("image/") }
  var isText: Bool { mimeType.hasPrefix("text/") }
}
