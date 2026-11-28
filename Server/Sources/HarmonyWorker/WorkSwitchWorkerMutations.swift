import HarmonyCore

/// The worker's side of chats that switch to Work (docs/DATA.md, Chats that
/// switch to Work).
enum WorkSwitchWorkerMutations {
  /// Switches the reply's chat to Work, in the folder the model named or
  /// else the default one, and answers the saved row. A conversation this
  /// reply already switched is answered as it is, so a retried call changes
  /// nothing.
  static func switchToWork(_ rows: HarmonyRows, _ arguments: WorkSwitchArguments) async throws -> ConversationRecord {
    let key = ConversationRecord.Key(owner: arguments.owner, conversation: arguments.conversation)
    if let existing = try await rows.find(key), existing.kind == .work,
      existing.upgrade?.by == .model, existing.upgrade?.after == arguments.reply
    {
      return existing
    }
    var folder = arguments.folder
    if folder == nil, let chat = try await rows.find(key) {
      folder = try await ConversationUpgradeMutations.defaultFolder(for: chat, rows: rows)
    }
    return try await ConversationUpgradeMutations.switchToWork(
      owner: arguments.owner, conversation: arguments.conversation, folder: folder, rows: rows
    ) { _ in
      WorkUpgrade(by: .model, after: arguments.reply, reason: arguments.reason, at: arguments.at)
    }
  }
}
