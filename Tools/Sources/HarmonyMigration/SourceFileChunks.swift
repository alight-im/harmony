import Foundation

/// The bytes of a file in the V1 store, read-only, in chunks.
struct SourceFileChunks: AsyncSequence {
  typealias Element = Data
  typealias Failure = any Error

  let url: URL
  var chunkSize = 256 * 1024

  func makeAsyncIterator() -> Iterator { Iterator(url: url, chunkSize: chunkSize) }

  struct Iterator: AsyncIteratorProtocol {
    fileprivate let url: URL
    fileprivate let chunkSize: Int
    private var handle: FileHandle?
    private var finished = false

    fileprivate init(url: URL, chunkSize: Int) {
      self.url = url
      self.chunkSize = chunkSize
    }

    mutating func next() async throws -> Data? {
      guard !finished else { return nil }
      if handle == nil { handle = try FileHandle(forReadingFrom: url) }
      if let chunk = try handle?.read(upToCount: chunkSize), !chunk.isEmpty { return chunk }
      finished = true
      try handle?.close()
      handle = nil
      return nil
    }
  }
}
