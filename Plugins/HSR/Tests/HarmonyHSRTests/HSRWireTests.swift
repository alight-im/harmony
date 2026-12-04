import Foundation
import HarmonyHSR
import Testing

/// HSR's wire encoding (``HSRWire``), Kten, on both ends of a call.
@Suite("HSR wire")
struct HSRWireTests {
  @Test("the hand-written failure is the encoder's own answer", arguments: ["short", String(repeating: "é", count: 300)])
  func failureDocument(message: String) throws {
    let written = HSRWire.failureDocument(message)
    #expect(written == (try HSRWire.encode(HSRHostResponse(payload: nil, error: message))))
    let answer = try HSRWire.decode(HSRHostResponse.self, from: written)
    #expect(answer.error == message)
    #expect(answer.payload == nil)
  }

  @Test("an answer's payload comes back as it was sent")
  func payloadRoundTrip() throws {
    let page = HSRPage(id: "p", parent: nil, title: "Notes", order: 2.5, version: 3, created: 1, updated: 2)
    let answer = try HSRWire.encode(HSRHostResponse(payload: try HSRWire.encode([page]), error: nil))
    #expect(try HSRWire.decode([HSRPage].self, from: HSRRemoteCall.payload(of: answer)) == [page])
  }

  @Test("an answer that is not Kten is refused, not read as empty")
  func refusesOtherBytes() {
    #expect(throws: (any Error).self) {
      try HSRRemoteCall.payload(of: Data(#"{"payload":null}"#.utf8))
    }
  }
}
