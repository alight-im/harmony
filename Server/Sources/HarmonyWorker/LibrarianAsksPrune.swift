/// The arguments of `harmony-librarian-asks-prune`.
struct LibrarianAsksPrune: Codable, Sendable {
  /// Asks last changed before this are deleted, in milliseconds since 1970.
  var before: Int64
}
