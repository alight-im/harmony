import Foundation

/// Compares a V1 blob with the bytes of a stored object.
enum BlobComparison {
  /// Whether the stored chunks hold exactly the bytes of the file at `url`.
  static func isEqual(_ stored: AsyncThrowingStream<Data, any Error>, toFileAt url: URL) async throws -> Bool {
    let handle = try FileHandle(forReadingFrom: url)
    let isEqual: Bool
    do {
      isEqual = try await compare(stored, to: handle)
    } catch {
      do {
        try handle.close()
      } catch let closeError {
        throw MigrationError.cleanupFailed("closing \(url.lastPathComponent): \(closeError)", after: "\(error)")
      }
      throw error
    }
    try handle.close()
    return isEqual
  }

  private static func compare(_ stored: AsyncThrowingStream<Data, any Error>, to handle: FileHandle) async throws -> Bool {
    for try await chunk in stored {
      guard let expected = try handle.read(upToCount: chunk.count), expected == chunk else { return false }
    }
    return (try handle.read(upToCount: 1) ?? Data()).isEmpty
  }
}
