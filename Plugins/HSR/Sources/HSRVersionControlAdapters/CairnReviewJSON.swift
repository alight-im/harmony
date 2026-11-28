/// The part of `cairn review <repo> <id> --json` the Cairn adapter reads:
/// Cairn's own answer, JSON as Cairn prints it (an external wire contract).
struct CairnReviewJSON: Decodable {
  struct Changeset: Decodable {
    var id: Int
    var title: String
    var description: String?
    var author: String
    /// The latest revision's number.
    var revisions: Int
    /// `in review`, `queued`, `landed`, `abandoned`, `conflicted`, …
    var state: String
  }

  struct Diff: Decodable {
    var base: Int
    var revision: Int
    var files: [File]
  }

  struct File: Decodable {
    var path: String
    /// `put` or `delete`.
    var op: String
    /// The blob before the change; nil for a new file.
    var before: String?
    var patch: String?
  }

  var changeset: Changeset
  var diff: Diff
}
