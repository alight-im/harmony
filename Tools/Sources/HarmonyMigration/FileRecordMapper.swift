import HarmonyCore

/// Turns V1 file registrations into `files` rows.
enum FileRecordMapper {
  /// The row for the `file.<id>` setting `setting`.
  ///
  /// Empty `conversation`, `message` and `source` become nil. `location` is the file store key, or nil when
  /// the store has no bytes for the file.
  static func map(owner: String, id: String, setting: LegacyValue, location: String?) -> FileRecord {
    FileRecord(
      owner: owner,
      file: id,
      filename: setting.text("filename"),
      mimeType: setting.text("mime"),
      size: setting.int("size"),
      location: location,
      created: setting.int("created"),
      conversation: nonEmpty(setting.text("conversation")),
      message: nonEmpty(setting.text("message")),
      source: nonEmpty(setting.text("source"))
    )
  }

  /// The row for an attachment V1 kept no `file.<id>` setting for: what the message knows of it.
  static func derive(owner: String, use: AttachmentUse, conversation: LegacyConversation, location: String?) -> FileRecord {
    FileRecord(
      owner: owner,
      file: use.attachment.id,
      filename: use.attachment.filename,
      mimeType: use.attachment.mime,
      size: use.attachment.size,
      location: location,
      created: use.created,
      conversation: conversation.id,
      message: use.message
    )
  }

  private static func nonEmpty(_ text: String) -> String? { text.isEmpty ? nil : text }
}
