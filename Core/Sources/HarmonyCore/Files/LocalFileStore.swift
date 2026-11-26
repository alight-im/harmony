import Foundation

/// A `FileStore` that keeps each object as a file under a root directory.
///
/// The key `files/user_1/abc` is the file `<root>/files/user_1/abc`. Writes go
/// to a temporary file under `<root>/.incoming` and are moved into place when
/// complete, so readers never see a partial object. Uses only Foundation.
public struct LocalFileStore: FileStore {
  /// The directory holding the objects.
  public let root: URL
  private let chunkSize = 256 * 1024

  /// Opens the store, creating `root` when it does not exist.
  public init(root: URL) throws {
    self.root = root
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  }

  @discardableResult
  public func put<Chunks: AsyncSequence>(_ chunks: Chunks, forKey key: FileKey) async throws -> FileMetadata
  where Chunks.Element == Data, Chunks.Failure == any Error {
    let manager = FileManager.default
    let incoming = root.appending(path: ".incoming", directoryHint: .isDirectory)
    try manager.createDirectory(at: incoming, withIntermediateDirectories: true)
    let partial = incoming.appending(path: UUID().uuidString)
    guard manager.createFile(atPath: partial.path, contents: nil) else {
      throw FileStoreError.backend("cannot create \(partial.path)")
    }
    var size: Int64 = 0
    do {
      let handle = try FileHandle(forWritingTo: partial)
      do {
        for try await chunk in chunks {
          try handle.write(contentsOf: chunk)
          size += Int64(chunk.count)
        }
        try handle.synchronize()
        try handle.close()
      } catch {
        // The write's error is the one that matters; a failed close on top
        // of it is added to it.
        do { try handle.close() } catch let closing {
          throw FileStoreError.backend("\(error); closing \(partial.path) also failed: \(closing)")
        }
        throw error
      }
      let destination = url(for: key)
      try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
      if manager.fileExists(atPath: destination.path) {
        _ = try manager.replaceItemAt(destination, withItemAt: partial)
      } else {
        try manager.moveItem(at: partial, to: destination)
      }
    } catch {
      do { try manager.removeItem(at: partial) } catch let removing {
        throw FileStoreError.backend("\(error); removing \(partial.path) also failed: \(removing)")
      }
      throw error
    }
    return FileMetadata(size: size)
  }

  public func get(_ key: FileKey) async throws -> AsyncThrowingStream<Data, any Error> {
    let location = url(for: key)
    guard FileManager.default.fileExists(atPath: location.path) else { throw FileStoreError.notFound(key) }
    let reader = try LocalFileReader(url: location, chunkSize: chunkSize)
    return AsyncThrowingStream(unfolding: { try await reader.next() })
  }

  public func metadata(of key: FileKey) async throws -> FileMetadata? {
    let path = url(for: key).path
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else { return nil }
    let attributes = try FileManager.default.attributesOfItem(atPath: path)
    guard let size = attributes[.size] as? NSNumber else { return nil }
    return FileMetadata(size: size.int64Value)
  }

  public func delete(_ key: FileKey) async throws {
    let location = url(for: key)
    guard FileManager.default.fileExists(atPath: location.path) else { return }
    try FileManager.default.removeItem(at: location)
  }

  private func url(for key: FileKey) -> URL {
    key.segments.reduce(root) { $0.appending(path: $1) }
  }
}
