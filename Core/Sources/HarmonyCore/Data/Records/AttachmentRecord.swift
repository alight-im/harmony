/// What an attachment holds.
public enum AttachmentKind: String, Codable, Sendable {
  case file
  case image
  case code
  case link
}

/// A file sent with a message. The bytes live in the file store (`FileStore`);
/// the row keeps what the UI shows and the store key of the bytes.
public struct AttachmentRecord: Codable, Sendable, Equatable, Identifiable {
  public var attachment: String
  public var kind: AttachmentKind
  public var filename: String
  public var mimeType: String
  public var size: Int
  /// The file store key of the bytes (not a URL), or nil when they are not stored.
  public var location: String?

  public var id: String { attachment }

  public init(attachment: String, kind: AttachmentKind, filename: String, mimeType: String, size: Int, location: String? = nil) {
    self.attachment = attachment
    self.kind = kind
    self.filename = filename
    self.mimeType = mimeType
    self.size = size
    self.location = location
  }
}
