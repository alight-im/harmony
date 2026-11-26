import AISubscriptions
import Foundation

/// Passes a streamed OpenAI response through unchanged while watching for a
/// usage-limit error inside it (a `response.failed` event), and reports the
/// first one.
actor UsageLimitScanner {
  private var chunks: AsyncThrowingStream<Data, any Error>.AsyncIterator
  private let onLimit: @Sendable () async -> Void
  /// The end of the previous chunk, so a code split across two is found.
  private var tail = ""
  private var reported = false

  init(_ body: AsyncThrowingStream<Data, any Error>, onLimit: @escaping @Sendable () async -> Void) {
    self.chunks = body.makeAsyncIterator()
    self.onLimit = onLimit
  }

  /// The next chunk of the body.
  func next() async throws -> Data? {
    var iterator = chunks
    let next = try await iterator.next(isolation: #isolation)
    chunks = iterator
    guard let chunk = next else { return nil }
    if !reported {
      let text = tail + String(decoding: chunk, as: UTF8.self)
      if OpenAISignIn.usageLimitCodes.contains(where: text.contains) {
        reported = true
        await onLimit()
      }
      tail = String(text.suffix(64))
    }
    return chunk
  }

  /// `body` with the scanner in its path.
  static func watching(
    _ body: AsyncThrowingStream<Data, any Error>, onLimit: @escaping @Sendable () async -> Void
  ) -> AsyncThrowingStream<Data, any Error> {
    let scanner = UsageLimitScanner(body, onLimit: onLimit)
    return AsyncThrowingStream(unfolding: { try await scanner.next() })
  }
}
