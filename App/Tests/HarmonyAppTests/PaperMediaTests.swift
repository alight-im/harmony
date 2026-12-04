import Foundation
import Testing
@testable import HarmonyApp

@Suite("Paper file links")
struct PaperMediaTests {
  @Test func roundTrip() throws {
    let media = try #require(PaperMedia(id: UUID(), name: "Étude 🎨.png", size: 546))
    #expect(PaperMedia(markdown: media.markdown) == media)
    #expect(PaperMedia(markdown: "text " + media.markdown) == nil)
    #expect(PaperMedia(markdown: media.markdown + " after") == nil)
    #expect(PaperMedia(markdown: media.markdown.replacingOccurrences(of: media.file, with: "../other")) == nil)
  }

  @Test func limits() {
    #expect(PaperMedia(id: UUID(), name: "../a", size: 3) == nil)
    #expect(PaperMedia(id: UUID(), name: ".private", size: 0) == nil)
    #expect(PaperMedia(id: UUID(), name: "huge", size: PaperMedia.limit + 1) == nil)
    #expect(PaperMedia(id: UUID(), name: "file", size: PaperMedia.limit) != nil)
  }
}
