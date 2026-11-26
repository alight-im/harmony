import Foundation
import HarmonyCore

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

/// A normalized artifact used by the card and the viewer. Built either from a
/// live `create_artifact`/`update_artifact` tool part (the full content rides in
/// the tool `input`; the `output` carries the persisted id) or from a fetched
/// row of the `artifacts` table.
struct ArtifactView: Identifiable, Hashable, Sendable {
  var artifactId: String?
  var identifier: String
  var title: String
  var type: ArtifactType
  var language: String?
  var content: String
  var version: Int?

  var id: String { artifactId ?? identifier }

  var typeLabel: String { type.displayLabel(language: language) }

  /// Builds an ArtifactView from a message part when it is a create/update
  /// artifact tool call. Returns nil for any other part. The tool `input` and
  /// `output` are pretty-printed JSON strings (see `JSONValue.displayString`),
  /// so they parse back into dictionaries here.
  static func fromToolPart(_ part: MessagePart) -> ArtifactView? {
    guard part.tool == "create_artifact" || part.tool == "update_artifact" else { return nil }
    let input = parseJSONObject(part.input) ?? [:]
    let output = part.output.flatMap(Self.parseJSONObject) ?? [:]
    let content = input["content"] as? String ?? ""
    let artifactId = output["artifactId"] as? String
    guard !content.isEmpty || artifactId != nil else { return nil }
    let identifier =
      (input["identifier"] as? String) ?? (output["identifier"] as? String) ?? "artifact"
    let typeRaw = (input["type"] as? String) ?? (output["type"] as? String)
    return ArtifactView(
      artifactId: artifactId,
      identifier: identifier,
      title: (input["title"] as? String) ?? (output["title"] as? String) ?? "Untitled",
      type: ArtifactType(lenient: typeRaw),
      language: input["language"] as? String,
      content: content,
      version: (output["version"] as? NSNumber)?.intValue
    )
  }

  private static func parseJSONObject(_ string: String) -> [String: Any]? {
    guard let data = string.data(using: .utf8) else { return nil }
    do {
      return try JSONSerialization.jsonObject(with: data) as? [String: Any]
    } catch {
      // A tool part's input is incomplete while it streams in, so text that
      // is not yet JSON is the expected "no object (yet)", not a failure.
      return nil
    }
  }
}

extension ArtifactView {
  /// Builds an ArtifactView from a row of the `artifacts` table.
  init(_ record: ArtifactRecord) {
    self.init(
      artifactId: record.artifact,
      identifier: record.artifact,
      title: record.title,
      type: ArtifactType(lenient: record.type.rawValue),
      language: record.language,
      content: record.content,
      version: nil
    )
  }
}
