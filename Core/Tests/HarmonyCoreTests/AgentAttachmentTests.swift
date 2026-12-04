import AI
import Foundation
import HarmonyCore
import Testing

/// What the model is given for each kind of attached file.
@Suite("Attachment inputs")
struct AgentAttachmentTests {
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
