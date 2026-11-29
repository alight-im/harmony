// HSR script SDK: part of the HarmonyHSR module every Work script imports.
/// What the librarian answers `HSR.librarian.ask` (docs/DATA.md, Asking the
/// librarian).
public struct HSRLibrarianAnswer: Codable, Sendable, Equatable {
  /// A few sentences at most.
  public var summary: String
  /// At most five excerpts backing the summary.
  public var mentions: [HSRLibrarianMention]

  public init(summary: String, mentions: [HSRLibrarianMention]) {
    self.summary = summary
    self.mentions = mentions
  }
}
