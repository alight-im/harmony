import Foundation

/// What a migration run reads and writes.
public struct MigrationOptions: Sendable {
  /// The V1 data directory (`~/.harmony`): `store/` is the owner's store, `users/<id>/` the other accounts'.
  /// Opened read-only; nothing in it is ever changed.
  public var source: URL
  /// The Clerk user id the root store `store/` belongs to (`HARMONY_OWNER` in V1's `server.env`).
  public var owner: String
  /// The V2 KwiftDB data directory to write (`HARMONY_DATA_DIRECTORY` of the new server).
  public var dataDirectory: URL
  /// The V2 file store root to write (`HARMONY_FILES_DIRECTORY` of the new server).
  public var filesDirectory: URL
  /// While verifying: compare the bytes of one blob in this many. 1 compares every blob.
  public var deepEvery: Int

  public init(source: URL, owner: String, dataDirectory: URL, filesDirectory: URL, deepEvery: Int = 50) {
    self.source = source
    self.owner = owner
    self.dataDirectory = dataDirectory
    self.filesDirectory = filesDirectory
    self.deepEvery = deepEvery
  }
}
