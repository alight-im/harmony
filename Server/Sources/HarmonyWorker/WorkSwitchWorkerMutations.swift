import HarmonyCore
import KwiftDB

/// The worker's side of a chat's switch to Work (docs/DATA.md, Where a
/// conversation works).
enum WorkSwitchWorkerMutations {
  /// Switches the reply's chat to Work, in its own folder and on its own
  /// computer, and answers the saved row. A conversation this reply already
  /// switched is answered as it is, so a retried call changes nothing.
  ///
  /// - Throws: `FunctionFailure.refused` when there is no such conversation,
  ///   or it is not a chat, or it is a sub-agent.
  static func switchToWork(_ rows: HarmonyRows, _ arguments: WorkSwitchArguments) async throws -> ConversationRecord {
    let key = ConversationRecord.Key(owner: arguments.owner, conversation: arguments.conversation)
    guard var record = try await rows.find(key) else { throw FunctionFailure.refused("no such conversation") }
    if record.kind == .work, record.upgrade?.after == arguments.reply { return record }
    guard record.kind == .chat, record.parent == nil, record.botID == nil else {
      throw FunctionFailure.refused("only a chat can switch to Work")
    }
    record.kind = .work
    record.upgrade = WorkUpgrade(after: arguments.reply, reason: arguments.reason, at: arguments.at)
    record.updated = arguments.at
    try await rows.save(record)
    return record
  }
}
