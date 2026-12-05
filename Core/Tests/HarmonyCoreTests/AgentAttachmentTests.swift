import AI
import Foundation
import HarmonyCore
import Testing

/// What the model is given for each kind of attached file.
@Suite("Attachment inputs")
struct AgentAttachmentTests {
  @Test("An image one pixel above the conversation limit needs scaling")
  func visionAttachmentBounds() {
    let png: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82]
    #expect(!ImageMediaType.needsScaling(Data(png + [0, 0, 11, 184, 0, 0, 0, 1])))
    let web = [UInt8]("RIFF    WEBP".utf8)
    let fixtures: [[UInt8]] = [
      png + [0, 0, 1, 0, 0, 0, 11, 185],
      [255, 216, 255, 225, 0, 4, 1, 2, 255, 255, 194, 0, 8, 8, 0, 7, 11, 185, 0],
      Array("GIF89a".utf8) + [1, 0, 185, 11],
      web + Array("VP8X    ".utf8) + [0, 0, 0, 0, 0, 0, 0, 184, 11, 0],
      web + Array("VP8     ".utf8) + [0, 0, 0, 157, 1, 42, 185, 11, 11, 0],
      web + Array("VP8L    ".utf8) + [47, 184, 11, 0, 0],
    ]
    for header in fixtures {
      #expect(ImageMediaType.needsScaling(Data(header)))
      #expect(ImageMediaType.needsScaling(Data([0] + header).dropFirst()))
      for size in 0..<header.count {
        #expect(!ImageMediaType.needsScaling(Data(header.prefix(size))))
      }
    }
    #expect(!ImageMediaType.needsScaling(Data([255, 216, 255, 225, 0, 0])))
  }

  @Test("images and PDFs go as themselves, text inline, and unreadable files as a note")
  func inputs() throws {
    let prompts = try AgentPromptLibrary.loadBundled()
    let png = Data([0x89, 0x50, 0x4E, 0x47])
    #expect(
      try AgentAttachment(filename: "a.png", mimeType: "image/png", data: png).input(prompts: prompts)
        == .image(AI.ImagePart(mediaType: "image/png", data: png)))
    #expect(
      try AgentAttachment(filename: "a.pdf", mimeType: "application/pdf", data: png).input(prompts: prompts)
        == .file(AI.FilePart(name: "a.pdf", mediaType: "application/pdf", data: png)))

    guard case .text(let text) = try AgentAttachment(filename: "notes.md", mimeType: "text/markdown", data: Data("hello".utf8))
      .input(prompts: prompts)
    else { Issue.record("text file did not become text"); return }
    #expect(text.text.contains("name=\"notes.md\""))
    #expect(text.text.contains("hello"))

    guard case .text(let note) = try AgentAttachment(filename: "gone.zip", mimeType: "application/zip", data: nil)
      .input(prompts: prompts)
    else { Issue.record("missing file did not become a note"); return }
    #expect(note.text.contains("could not be given to you"))
  }

  @Test("an image goes with the type its bytes show, not the type it was saved under")
  func imageTypeFromBytes() throws {
    let prompts = try AgentPromptLibrary.loadBundled()
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D])
    #expect(
      try AgentAttachment(filename: "Photo.jpg", mimeType: "image/jpeg", data: png).input(prompts: prompts)
        == .image(AI.ImagePart(mediaType: "image/png", data: png)))
    let webp = Data("RIFF\u{0}\u{0}\u{0}\u{0}WEBP".utf8)
    #expect(ImageMediaType.detect(in: webp) == "image/webp")
    #expect(ImageMediaType.detect(in: Data([0xFF, 0xD8, 0xFF, 0xE0])) == "image/jpeg")
    #expect(ImageMediaType.detect(in: Data("GIF89a".utf8)) == "image/gif")
    #expect(ImageMediaType.detect(in: Data("hello".utf8)) == nil)
  }
}
