import KwiftDB

/// The person asking for a conversation's title again (docs/DATA.md, Titles).
enum RetitleMutations {
  /// Records a `title` command for one of the caller's conversations; the
  /// worker names it again from its current branch.
  static let request = MutationFunction(name: HarmonyMutationName.conversationRetitle.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let retitle = try Check.arguments(RetitleConversation.self, from: arguments)
    try Check.id(retitle.command, "command")
    try Check.id(retitle.conversation, "conversation")
    guard BotRecord.id(forConversation: retitle.conversation) == nil else {
      throw FunctionFailure.refused("a Bot keeps its chosen name")
    }
    let rows = HarmonyRows(run)
    guard try await rows.find(ConversationRecord.Key(owner: owner, conversation: retitle.conversation)) != nil else {
      throw FunctionFailure.refused("no such conversation")
    }
    guard try await rows.find(CommandRecord.Key(owner: owner, command: retitle.command)) == nil else {
      throw FunctionFailure.refused("request already exists")
    }
    try await rows.save(
      CommandRecord(
        owner: owner, command: retitle.command, kind: .title, conversation: retitle.conversation,
        created: retitle.at, updated: retitle.at))
    return .bool(true)
  }
}
