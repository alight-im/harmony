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

  /// Temporary ownership of unreferenced uploads in the isolated Space preview.
  /// A sent file has its ordinary source and no reservation.
  public enum PreviewState: String, Sendable {
    case uploading = "harmony-preview.uploading"
    case pending = "harmony-preview.pending"
    case interrupted = "harmony-preview.interrupted"
    case discarded = "harmony-preview.discarded"
  }

  /// Only internal reservations use a source marker without a stored location.
  public var previewState: PreviewState? {
    guard location == nil, message == nil, conversation == nil, let source else { return nil }
    return PreviewState(rawValue: source)
  }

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
