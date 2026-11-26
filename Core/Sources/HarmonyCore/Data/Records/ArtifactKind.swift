/// How an artifact's content is read: the viewer previews `html`, `svg` and
/// `markdown` live and shows the others as source.
public enum ArtifactKind: String, Codable, Sendable, CaseIterable {
  case html
  case react
  case svg
  case mermaid
  case markdown
  case code
  case text
}
