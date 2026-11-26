import Foundation

/// Where Harmony keeps the bytes of files: attachments and Library texts.
///
/// The database keeps a file's metadata (`FileRecord`) and the key of its
/// bytes (`location`); the bytes themselves live in a `FileStore`, an object
/// store addressed by `FileKey`. Bytes move as asynchronous sequences of
/// chunks in both directions, so a large file is never held in memory whole.
///
/// `LocalFileStore` keeps objects in a directory. Another backend (S3 and the
/// like) only has to implement this protocol: keys are valid object names
/// there, `put` is all-or-nothing and `delete` of a missing key is not an
/// error.
public protocol FileStore: Sendable {
  /// Stores the chunks under `key`, replacing any object already there.
  ///
  /// The object appears all at once when the chunks end: a failure, or a
  /// chunk sequence that throws, leaves no partial object and keeps the old
  /// one.
  ///
  /// - Returns: What was stored.
  @discardableResult
  func put<Chunks: AsyncSequence>(_ chunks: Chunks, forKey key: FileKey) async throws -> FileMetadata
  where Chunks.Element == Data, Chunks.Failure == any Error

  /// The object's bytes, as chunks.
  ///
  /// - Throws: `FileStoreError.notFound` when there is no such object.
  func get(_ key: FileKey) async throws -> AsyncThrowingStream<Data, any Error>

  /// The object's metadata, or nil when there is no such object.
  func metadata(of key: FileKey) async throws -> FileMetadata?

  /// Removes the object. Removing a missing object does nothing.
  func delete(_ key: FileKey) async throws
}

extension FileStore {
  /// Whether an object is stored under `key`.
  public func exists(_ key: FileKey) async throws -> Bool {
    try await metadata(of: key) != nil
  }
}
