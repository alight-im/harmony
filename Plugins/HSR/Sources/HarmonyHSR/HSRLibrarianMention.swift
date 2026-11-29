// HSR script SDK: part of the HarmonyHSR module every Work script imports.
/// One excerpt in a librarian's answer: the exact text, and where it is.
public struct HSRLibrarianMention: Codable, Sendable, Equatable {
  /// The memory page's id, or `profile` for the main profile and
  /// `work-profile` for the work profile.
  public var page: String
  /// The text exactly as that page holds it.
  public var text: String

  public init(page: String, text: String) {
    self.page = page
    self.text = text
  }
}
