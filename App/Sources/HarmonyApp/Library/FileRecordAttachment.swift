import HarmonyCore

extension FileRecord {
  /// This stored file as an attachment of a new message.
  var attachmentRecord: AttachmentRecord {
    AttachmentRecord(
      attachment: file, kind: isImage ? .image : .file, filename: filename, mimeType: mimeType, size: Int(size),
      location: location)
  }
}
