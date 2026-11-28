import Foundation
import KwiftDB

/// `harmony-librarian-ask`: queues a request for the librarian (docs/DATA.md,
/// Asking the librarian). A worker answers it into the row, which the asker
/// follows with `harmony-librarian-ask`'s query.
public enum LibrarianAskMutations {
  /// The longest request the librarian takes, in characters.
  static let maximumRequest = 4_000

  static let ask = MutationFunction(name: HarmonyMutationName.librarianAsk.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let start = try Check.arguments(LibrarianAskStart.self, from: arguments)
    let request = start.request.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !request.isEmpty else { throw FunctionFailure.refused("the request is empty") }
    guard request.count <= maximumRequest else { throw FunctionFailure.refused("the request is too long") }
    let rows = HarmonyRows(run)
    let key = LibrarianAskRecord.Key(owner: owner, ask: start.ask)
    if let existing = try await rows.find(key) { return try Check.answer(existing) }
    let record = LibrarianAskRecord(
      owner: owner, ask: start.ask, conversation: start.conversation, request: request, state: .queued,
      created: start.at, updated: start.at)
    try await rows.save(record)
    return try Check.answer(record)
  }
}
