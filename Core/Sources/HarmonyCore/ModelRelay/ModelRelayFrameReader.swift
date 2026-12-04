/// Pulls one frame at a time from a byte stream, preserving any frames that
/// arrived in the same transport read. Only one caller may read at a time.
public actor ModelRelayFrameReader<Chunks: AsyncSequence & Sendable> where Chunks.Element == [UInt8] {
  /// Two concurrent readers cannot safely share one stream iterator.
  public enum Failure: Error, Sendable { case concurrentRead }
  private var iterator: Chunks.AsyncIterator
  private var decoder = ModelRelayFraming.Decoder()
  private var bytes: [UInt8] = []
  private var offset = 0
  private var frames: [ModelRelayFrame] = []
  private var frameOffset = 0
  private var reading = false
  private var ended = false

  /// Opens a single-consumer frame reader over incoming transport chunks.
  public init(_ chunks: Chunks) { iterator = chunks.makeAsyncIterator() }

  /// Returns the next frame, or nil at clean EOF. Incomplete frames throw.
  public func next() async throws -> ModelRelayFrame? {
    guard !reading else { throw Failure.concurrentRead }
    reading = true
    defer { reading = false }
    while true {
      try Task.checkCancellation()
      if frameOffset < frames.count {
        let frame = frames[frameOffset]
        frameOffset += 1
        return frame
      }
      frames.removeAll(keepingCapacity: true)
      frameOffset = 0
      if offset < bytes.count {
        let count = min(ModelRelayFraming.maximumInput, bytes.count - offset)
        frames = try decoder.append(Array(bytes[offset..<(offset + count)]))
        offset += count
        continue
      }
      if ended { return nil }
      var current = iterator
      let next = try await current.next(isolation: self)
      iterator = current
      guard let next else {
        try decoder.finish()
        ended = true
        return nil
      }
      bytes = next
      offset = 0
    }
  }
}
