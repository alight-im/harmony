import AI
import Foundation

/// A file the user's turn carries, with its bytes, as the harness gives it to
/// the model: images as images, PDFs as files, text as text in the turn, and
/// anything else as a note that it could not be read.
public struct AgentAttachment: Sendable, Equatable {
  public var filename: String
  public var mimeType: String
  /// The bytes, or nil when they could not be loaded.
  public var data: Data?

  public init(filename: String, mimeType: String, data: Data?) {
    self.filename = filename
    self.mimeType = mimeType
    self.data = data
  }

  /// The model input for this file, using the `attachment.*` prompt sections.
  public func input(prompts: AgentPromptLibrary) throws -> AI.Input {
    let values = ["name": filename, "type": mimeType]
    guard let data else {
      return .text(AI.TextPart(try prompts.render(section: AgentPromptLibrary.attachmentUnreadableSection, values: values)))
    }
    if mimeType.hasPrefix("image/") {
      // The bytes decide: a file saved under the wrong type, which the
      // provider would refuse, still goes as what it is.
      return .image(AI.ImagePart(mediaType: ImageMediaType.detect(in: data) ?? mimeType, data: data))
    }
    if mimeType == "application/pdf" { return .file(AI.FilePart(name: filename, mediaType: mimeType, data: data)) }
    if let text = String(data: data, encoding: .utf8) {
      var withContent = values
      withContent["content"] = text
      return .text(AI.TextPart(try prompts.render(section: AgentPromptLibrary.attachmentTextSection, values: withContent)))
    }
    return .text(AI.TextPart(try prompts.render(section: AgentPromptLibrary.attachmentUnreadableSection, values: values)))
  }
}
