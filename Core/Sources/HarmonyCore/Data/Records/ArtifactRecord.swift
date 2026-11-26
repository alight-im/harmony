/// One row of the `artifacts` table: a document, page of code or drawing the
/// model or a person made.
public struct ArtifactRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// The artifact id, a lowercase UUID.
  public var artifact: String
  public var type: ArtifactKind
  public var title: String
  /// The language of a `code` artifact; nil otherwise.
  public var language: String?
  public var content: String
  /// The conversation the artifact was made in; nil when a person made it.
  public var conversation: String?
  /// The message that made it; nil when a person made it.
  public var message: String?
  /// The project the artifact belongs to, or nil.
  public var project: String?
  public var created: Int64
  public var updated: Int64

  public var id: String { artifact }

  public init(
    owner: String,
    artifact: String,
    type: ArtifactKind,
    title: String,
    language: String? = nil,
    content: String,
    conversation: String? = nil,
    message: String? = nil,
    project: String? = nil,
    created: Int64,
    updated: Int64
  ) {
    self.owner = owner
    self.artifact = artifact
    self.type = type
    self.title = title
    self.language = language
    self.content = content
    self.conversation = conversation
    self.message = message
    self.project = project
    self.created = created
    self.updated = updated
  }
}
