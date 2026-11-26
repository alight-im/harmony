/// One row of the `files` table: a file the account stored, whether or not a
/// message carries it (the Library lists them all).
public struct FileRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// The file id, a lowercase UUID.
  public var file: String
  public var filename: String
  public var mimeType: String
  /// The size in bytes.
  public var size: Int64
  /// The file store key holding the bytes (`FileStore`), or nil when the bytes are not stored.
  public var location: String?
  public var created: Int64
  /// The conversation the file was added in, or nil for a Library text.
  public var conversation: String?
  /// The message that carried the file, or nil.
  public var message: String?
  /// Where the file came from when not an upload, such as `chatgpt`.
  public var source: String?

  public var id: String { file }

  public init(
    owner: String,
    file: String,
    filename: String,
    mimeType: String,
    size: Int64,
    location: String? = nil,
    created: Int64,
    conversation: String? = nil,
    message: String? = nil,
    source: String? = nil
  ) {
    self.owner = owner
    self.file = file
    self.filename = filename
    self.mimeType = mimeType
    self.size = size
    self.location = location
    self.created = created
    self.conversation = conversation
    self.message = message
    self.source = source
  }
}
