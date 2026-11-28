/// The arguments of `harmony-librarian-ask-claim`.
struct LibrarianAskClaim: Codable, Sendable {
  var owner: String
  var ask: String
  /// The instance that will answer it.
  var instance: String
  var at: Int64
}
