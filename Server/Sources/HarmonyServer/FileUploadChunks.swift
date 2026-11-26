import Foundation
import NIOCore
import NIOFoundationCompat

/// An upload's body as `Data` chunks, ending with ``TooLarge`` once more than
/// `limit` bytes have come, so a body without a length cannot fill the disk.
struct FileUploadChunks<Base: AsyncSequence & Sendable>: AsyncSequence, Sendable where Base.Element == ByteBuffer {
  struct TooLarge: Error {}

  let base: Base
  let limit: Int

  struct AsyncIterator: AsyncIteratorProtocol {
    var base: Base.AsyncIterator
    let limit: Int
    var received = 0

    mutating func next(isolation actor: isolated (any Actor)? = #isolation) async throws -> Data? {
      guard let buffer = try await base.next(isolation: actor) else { return nil }
      received += buffer.readableBytes
      guard received <= limit else { throw TooLarge() }
      return Data(buffer: buffer)
    }
  }

  func makeAsyncIterator() -> AsyncIterator {
    AsyncIterator(base: base.makeAsyncIterator(), limit: limit)
  }
}
