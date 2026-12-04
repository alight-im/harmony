import Foundation
import HarmonyCore
import Kten
import Testing

@Suite struct ModelRelayFramingTests {
  @Test func framesSurviveFragmentationAndCoalescing() throws {
    let expected: [ModelRelayFrame] = [
      .metadata(Data("request".utf8)), .body(Data([0, 1, 2, 255])), .body(Data()),
      .metadata(Data("response".utf8)), .failure(Data("offline".utf8)), .end, .cancel,
    ]
    let encoded = try expected.flatMap { try ModelRelayFraming.encode($0) }
    for width in [1, 2, 7, encoded.count] {
      var decoder = ModelRelayFraming.Decoder()
      var decoded: [ModelRelayFrame] = []
      for start in stride(from: 0, to: encoded.count, by: width) {
        decoded += try decoder.append(Array(encoded[start..<min(start + width, encoded.count)]))
      }
      try decoder.finish()
      #expect(decoded == expected)
    }
  }

  @Test func rejectsInvalidAndIncompleteFrames() throws {
    var unknown = ModelRelayFraming.Decoder()
    #expect(throws: ModelRelayFrameError.unknownKind(255)) { try unknown.append([255, 0, 0, 0, 0]) }
    var oversized = ModelRelayFraming.Decoder()
    #expect(throws: ModelRelayFrameError.tooLarge) { try oversized.append([1, 255, 255, 255, 255]) }
    var control = ModelRelayFraming.Decoder()
    #expect(throws: ModelRelayFrameError.unexpectedPayload) { try control.append([3, 0, 0, 0, 1]) }
    var truncated = ModelRelayFraming.Decoder()
    _ = try truncated.append([2, 0, 0, 0, 3, 1])
    #expect(throws: ModelRelayFrameError.truncated) { try truncated.finish() }
    #expect(throws: ModelRelayFrameError.tooLarge) {
      try ModelRelayFraming.encode(.body(Data(repeating: 0, count: ModelRelayFraming.maximumPayload + 1)))
    }
  }

  @Test func responseHeadLeavesCookiesOut() {
    let head = ModelRelayResponseHead(status: 200, headers: ["Set-Cookie": "session", "retry-after": "3"])
    #expect(head.headers == ["retry-after": "3"])
  }

  @Test func readerPreservesCoalescedFramesAcrossPulls() async throws {
    let expected: [ModelRelayFrame] = [.metadata(Data("hello".utf8)), .metadata(Data("head".utf8)), .body(Data("body".utf8)), .end]
    let wire = try expected.flatMap { try ModelRelayFraming.encode($0) }
    let chunks = AsyncStream<[UInt8]> { continuation in continuation.yield(wire); continuation.finish() }
    let reader = ModelRelayFrameReader(chunks)
    for frame in expected { #expect(try await reader.next() == frame) }
    #expect(try await reader.next() == nil)
  }

  /// A long answer decodes in one pass, whatever its length.
  @Test(.timeLimit(.minutes(1))) func decodesALongAnswer() throws {
    let chunk = Data((0..<4_096).map { UInt8(truncatingIfNeeded: $0) })
    let encoded = try ModelRelayFraming.encode(.body(chunk))
    var decoder = ModelRelayFraming.Decoder()
    for _ in 0..<4_096 { #expect(try decoder.append(encoded) == [.body(chunk)]) }
    try decoder.finish()
  }
}
