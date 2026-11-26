import HarmonyCore

/// The body of the title writer's server-only mutation (docs/DATA.md,
/// Titles). Safe to run twice.
enum ConversationTitleMutations {
  /// Sets the conversation's title, and records it as the generated one,
  /// while its title is still the one the write replaces. Answers whether
  /// the title is now the written one.
  static func write(_ rows: HarmonyRows, _ write: ConversationTitleWrite) async throws -> Bool {
    let key = ConversationRecord.Key(owner: write.owner, conversation: write.conversation)
    guard var conversation = try await rows.find(key) else { return false }
    if conversation.title == write.title, conversation.generatedTitle == write.title { return true }
    guard conversation.title == write.replacing || conversation.title == write.title else { return false }
    conversation.title = write.title
    conversation.generatedTitle = write.title
    try await rows.save(conversation)
    return true
  }
}
