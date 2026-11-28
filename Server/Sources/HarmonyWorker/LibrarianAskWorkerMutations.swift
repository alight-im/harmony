import HarmonyCore
import KwiftDB

/// The worker's side of librarian asks (docs/DATA.md, Asking the librarian):
/// taking a queued ask, writing its answer, and deleting old ones. Each is
/// safe to run twice.
enum LibrarianAskWorkerMutations {
  /// Marks a queued ask as being answered by `claim.instance`. Answers
  /// whether this call took it: false when another instance did, or it is
  /// gone.
  static func claim(_ rows: HarmonyRows, _ claim: LibrarianAskClaim) async throws -> Bool {
    guard var record = try await rows.find(LibrarianAskRecord.Key(owner: claim.owner, ask: claim.ask)) else {
      return false
    }
    if record.state == .answering, record.instance == claim.instance { return true }
    guard record.state == .queued else { return false }
    record.state = .answering
    record.instance = claim.instance
    record.updated = claim.at
    try await rows.save(record)
    return true
  }

  /// Ends an ask with its answer, or as failed with the reason.
  static func finish(_ rows: HarmonyRows, _ finish: LibrarianAskFinish) async throws {
    guard var record = try await rows.find(LibrarianAskRecord.Key(owner: finish.owner, ask: finish.ask)) else { return }
    record.state = finish.answer == nil ? .failed : .answered
    record.answer = finish.answer
    record.failure = finish.answer == nil ? (finish.failure ?? "no answer") : nil
    record.updated = finish.at
    try await rows.save(record)
  }

  /// Deletes asks last changed before `prune.before`: the asker has long
  /// stopped waiting for them.
  static func prune(_ rows: HarmonyRows, _ prune: LibrarianAsksPrune) async throws {
    for record in try await rows.all(LibrarianAskRecord.self) where record.updated < prune.before {
      try await rows.remove(record.key)
    }
  }
}
