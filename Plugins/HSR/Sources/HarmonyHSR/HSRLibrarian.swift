// HSR script SDK: part of the HarmonyHSR module every Work script imports.
extension HSR {
  /// Luna, the librarian of the person's memory (docs/DATA.md, Asking the
  /// librarian).
  public static var librarian: HSRLibrarian { HSRLibrarian() }
}

/// Asks Luna, the librarian that keeps the person's memory (the main
/// profile, the work profile and the memory pages), in plain words
/// (docs/DATA.md, Asking the librarian).
public struct HSRLibrarian: Sendable {
  /// Asks the librarian `request` in plain words, such as "what do we know
  /// about the sync protocol?" or "note on the sync-protocol page that
  /// version 3 shipped". It looks memory up, and changes a page only when
  /// asked to. Answers a short summary and at most five mentions: the exact
  /// text from a page or profile and the page it came from, so the page
  /// need not be read again. Takes up to two minutes.
  public func ask(_ request: String) throws -> HSRLibrarianAnswer {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "librarian.ask", request: HSRLibrarianRequest(request: request),
      as: HSRLibrarianAnswer.self)
  }
}
