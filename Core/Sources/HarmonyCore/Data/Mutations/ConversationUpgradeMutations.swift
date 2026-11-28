import KwiftDB

/// `harmony-conversation-upgrade`, and the switch the worker's
/// `harmony-work-switch` shares (docs/DATA.md, Chats that switch to Work).
public enum ConversationUpgradeMutations {
  /// The person switches one of their chats to Work in the folder they
  /// picked; the switch follows the branch on screen.
  static let upgrade = MutationFunction(name: HarmonyMutationName.conversationUpgrade.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let upgrade = try Check.arguments(ConversationUpgrade.self, from: arguments)
    try Check.id(upgrade.conversation, "conversation")
    let record = try await switchToWork(
      owner: owner, conversation: upgrade.conversation, folder: upgrade.folder, rows: HarmonyRows(run)
    ) { chat in
      WorkUpgrade(by: .person, after: chat.activeLeaf, at: upgrade.at)
    }
    return try Check.answer(record)
  }

  /// Switches the chat `conversation` of `owner` to Work in `folder`, and
  /// answers the saved row.
  ///
  /// - Parameters:
  ///   - folder: A Work folder's `path`, or nil (or empty) for Cloud.
  ///   - upgrade: Makes the `upgrade` record from the chat as it was.
  /// - Throws: `FunctionFailure.refused` when there is no such
  ///   conversation, when it is not a chat or is a sub-agent, and when
  ///   `folder` is not one of the owner's Work folders.
  public static func switchToWork(
    owner: String, conversation: String, folder: String?, rows: HarmonyRows,
    upgrade: (ConversationRecord) -> WorkUpgrade
  ) async throws -> ConversationRecord {
    guard var record = try await rows.find(ConversationRecord.Key(owner: owner, conversation: conversation)) else {
      throw FunctionFailure.refused("no such conversation")
    }
    guard record.kind == .chat, record.parent == nil else {
      throw FunctionFailure.refused("only a chat can switch to Work")
    }
    let path = folder.flatMap { $0.isEmpty ? nil : $0 }
    if let path {
      let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
      guard folders.contains(where: { $0.path == path }) else {
        throw FunctionFailure.refused("no Work folder \(path)")
      }
    }
    let made = upgrade(record)
    record.kind = .work
    record.folder = path
    record.upgrade = made
    record.updated = made.at
    try await rows.save(record)
    return record
  }

  /// The folder a chat switches into when the model names none: the chat's
  /// own `folder` while it is still one of the owner's Work folders, else
  /// the folder of the owner's most recently updated Work conversation that
  /// has one, else nil (Cloud).
  public static func defaultFolder(for chat: ConversationRecord, rows: HarmonyRows) async throws -> String? {
    let paths = Set(try await rows.all(WorkFolderRecord.self, where: [.equals("owner", chat.owner)]).map(\.path))
    if let own = chat.folder, paths.contains(own) { return own }
    let work = try await rows.all(ConversationRecord.self, where: [
      .equals("owner", chat.owner), .equals("kind", ConversationKind.work),
    ])
    return work
      .filter { $0.folder.map(paths.contains) == true }
      .max { $0.updated < $1.updated }?
      .folder
  }
}
