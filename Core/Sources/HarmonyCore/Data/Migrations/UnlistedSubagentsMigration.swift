import KwiftDB

/// Migration 12: sub-agents are not in the person's lists, only inside
/// their parent's Tasks (docs/DATA.md, Sub-agents). Takes the navigation
/// entries (`conversation_index`, `project_conversation_index`) away from
/// every conversation with a `parent`, in place; the conversations and
/// their messages stay as they are.
struct UnlistedSubagentsMigration: DatabaseMigration {
  let id = 12
  let name = "unlisted-subagents"

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let catalog = await database.tables()
    guard let conversations = try await catalog.table(named: HarmonyTable.conversations.name) else {
      return "no conversations table"
    }
    let index = try await catalog.table(named: HarmonyTable.conversationIndex.name)
    let projectIndex = try await catalog.table(named: HarmonyTable.projectConversationIndex.name)
    var removed = 0
    for row in try await catalog.query(Query(table: conversations)) where row["parent"] != nil && row["parent"] != .null {
      let record = try ValueDecoder().decode(ConversationRecord.self, from: .document(row))
      guard record.parent != nil, record.temporary == nil else { continue }
      if let index {
        try await catalog.delete(index, primaryKey: ConversationIndexRecord(record).key.values)
      }
      if let projectIndex, let entry = ProjectConversationIndexRecord(record) {
        try await catalog.delete(projectIndex, primaryKey: entry.key.values)
      }
      removed += 1
    }
    log("\(name): \(removed) sub-agents taken out of the lists")
    return "\(removed) sub-agents unlisted"
  }

  /// No listed entry is a sub-agent.
  func verify(_ database: Database) async throws {
    let catalog = await database.tables()
    guard let index = try await catalog.table(named: HarmonyTable.conversationIndex.name) else { return }
    for row in try await catalog.query(Query(table: index)) {
      let entry = try ValueDecoder().decode(ConversationIndexRecord.self, from: .document(row))
      if entry.conversation.parent != nil {
        throw KwiftDBError.invalidRow("\(name): sub-agent \(entry.conversation.conversation) is still listed")
      }
    }
  }
}
