/// Whose facts wait to be folded, and into which profile: the main one or
/// the work profile (docs/DATA.md, Work memory).
struct MemoryFoldKey: Hashable, Sendable {
  var owner: String
  var work: Bool
}
