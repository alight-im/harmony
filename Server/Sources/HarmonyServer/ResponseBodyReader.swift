import AsyncHTTPClient
import Foundation
import NIOCore
import NIOFoundationCompat

/// Reads a response body one chunk at a time, for an `AsyncThrowingStream`
/// that pulls from it.
actor ResponseBodyReader {
  private var chunks: HTTPClientResponse.Body.AsyncIterator

  init(_ body: HTTPClientResponse.Body) {
    chunks = body.makeAsyncIterator()
  }

  /// The next chunk, or nil once the body has ended.
  func next() async throws -> Data? {
    // An actor cannot advance its own stored iterator across a suspension,
    // so it advances a copy and keeps that.
    var iterator = chunks
    let buffer = try await iterator.next(isolation: self)
    chunks = iterator
    return buffer.map { Data(buffer: $0) }
  }
}
