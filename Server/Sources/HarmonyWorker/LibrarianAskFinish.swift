import HarmonyCore

/// The arguments of `harmony-librarian-ask-finish`: the answer, or why there
/// is none.
struct LibrarianAskFinish: Codable, Sendable {
  var owner: String
  var ask: String
  var answer: LibrarianAnswer?
  var failure: String?
  var at: Int64
}
