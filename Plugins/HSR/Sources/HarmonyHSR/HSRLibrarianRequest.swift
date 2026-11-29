// HSR script SDK: part of the HarmonyHSR module every Work script imports.
/// The arguments of `HSR.librarian.ask`, as its host reads them.
public struct HSRLibrarianRequest: Codable, Sendable {
  /// What is asked, in plain words.
  public var request: String

  public init(request: String) {
    self.request = request
  }
}
