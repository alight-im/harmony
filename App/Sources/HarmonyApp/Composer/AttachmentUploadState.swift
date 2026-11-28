import HarmonyCore

/// Where a waiting file's upload stands. Files upload as soon as they are
/// added to the composer, so a message is only sent once every file is
/// stored (``ComposerAttachments/isReady``).
enum AttachmentUploadState: Equatable, Sendable {
  /// Converting (photos become JPEG) and uploading.
  case uploading
  /// Stored; the message carries this record.
  case uploaded(AttachmentRecord)
  /// The upload failed with this error; the thumbnail offers a retry.
  case failed(String)
}
