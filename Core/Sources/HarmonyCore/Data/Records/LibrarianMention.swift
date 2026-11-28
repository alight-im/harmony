/// One excerpt of memory in a librarian's answer: the exact text, and where
/// it is (docs/DATA.md, Asking the librarian).
public struct LibrarianMention: Codable, Sendable, Equatable {
  /// The page's id, or `profile` for the main profile and `work-profile` for
  /// the work profile.
  public var page: String
  /// The text exactly as the page holds it.
  public var text: String

  public init(page: String, text: String) {
    self.page = page
    self.text = text
  }
}
