/// One revision of a change, whole: what an adapter's `vcs.snapshot`
/// answers (docs/REVIEW.md, Adapters).
public struct HSRChangeSnapshot: Codable, Sendable, Hashable {
  public var reference: HSRChangeReference
  public var revision: String
  public var title: String
  public var description: String
  public var author: String
  public var base: String
  public var url: String?
  public var files: [HSRChangedFile]

  public init(
    reference: HSRChangeReference, revision: String, title: String, description: String, author: String,
    base: String, url: String? = nil, files: [HSRChangedFile]
  ) {
    self.reference = reference
    self.revision = revision
    self.title = title
    self.description = description
    self.author = author
    self.base = base
    self.url = url
    self.files = files
  }
}
