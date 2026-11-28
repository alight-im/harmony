/// What the librarian answers an ask: a small summary, and the exact
/// excerpts of memory that back it, so the asker need not read the pages
/// again (docs/DATA.md, Asking the librarian).
public struct LibrarianAnswer: Codable, Sendable, Equatable {
  /// A few sentences at most.
  public var summary: String
  /// At most five excerpts, each found verbatim where it says it came from.
  public var mentions: [LibrarianMention]

  public init(summary: String, mentions: [LibrarianMention]) {
    self.summary = summary
    self.mentions = mentions
  }
}
