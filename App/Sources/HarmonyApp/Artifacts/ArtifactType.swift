/// How an artifact renders in the viewer: a live preview (HTML/SVG/Markdown) or
/// code-only. Mirrors the backend `ArtifactType`.
enum ArtifactType: String, Codable, Sendable, Hashable {
  case html
  case react
  case svg
  case mermaid
  case markdown
  case code
  case text

  /// Lenient decode: anything unrecognized becomes plain text.
  init(lenient raw: String?) {
    self = raw.flatMap(ArtifactType.init(rawValue:)) ?? .text
  }

  /// Whether this type renders a live preview (vs. showing code only).
  var hasLivePreview: Bool {
    self == .html || self == .svg || self == .markdown
  }

  /// Short label shown on the card and viewer subtitle.
  func displayLabel(language: String?) -> String {
    switch self {
    case .html: return "HTML"
    case .react: return "React"
    case .svg: return "SVG"
    case .mermaid: return "Diagram"
    case .markdown: return "Document"
    case .text: return "Text"
    case .code:
      if let language, !language.isEmpty {
        return language.prefix(1).uppercased() + language.dropFirst()
      }
      return "Code"
    }
  }

  /// File extension used when saving/sharing the artifact.
  func fileExtension(language: String?) -> String {
    switch self {
    case .html: return "html"
    case .svg: return "svg"
    case .react: return "jsx"
    case .markdown: return "md"
    case .mermaid: return "mmd"
    case .text: return "txt"
    case .code:
      let ext = (language ?? "txt").lowercased().filter { $0.isLetter || $0.isNumber }
      return ext.isEmpty ? "txt" : ext
    }
  }
}
