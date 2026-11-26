import Foundation
import Logging

/// Reads one file in chunks for `LocalFileStore.get`.
actor LocalFileReader {
  private let handle: FileHandle
  private let chunkSize: Int

  init(url: URL, chunkSize: Int) throws {
    self.handle = try FileHandle(forReadingFrom: url)
    self.chunkSize = chunkSize
  }

  /// Closes a file whose reader stopped before its end. A deinitializer
  /// cannot throw, so a failed close is logged with its error.
  deinit {
    do { try handle.close() } catch {
      Logger(label: "harmony.files").warning("could not close a file read", metadata: ["error": "\(error)"])
    }
  }

  /// The next chunk, or nil at the end of the file (which also closes it).
  func next() throws -> Data? {
    guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else {
      try handle.close()
      return nil
    }
    return chunk
  }
}
