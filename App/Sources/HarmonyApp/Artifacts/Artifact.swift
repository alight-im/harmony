import Foundation
import HarmonyCore

/// A normalized artifact used by the card and the viewer. Built either from a
/// `create_artifact`/`update_artifact` tool call (the full content rides in
/// the call's arguments) or from a fetched row of the `artifacts` table.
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
  /// artifact tool call that carries content. Returns nil for any other part.
  ///
  /// The arguments come from the call's typed ``MessagePart/fields``. A call
  /// stored before fields were kept, or one still streaming in with no
  /// content yet, has none, so it shows as an ordinary tool call.
  static func fromToolPart(_ part: MessagePart) -> ArtifactView? {
    guard part.tool == "create_artifact" || part.tool == "update_artifact" else { return nil }
    guard let content = part.field("content"), !content.isEmpty else { return nil }
    return ArtifactView(
      artifactId: nil,
      identifier: part.field("identifier") ?? "artifact",
      title: part.field("title") ?? "Untitled",
      type: ArtifactType(lenient: part.field("type")),
      language: part.field("language"),
      content: content,
      version: nil
    )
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
