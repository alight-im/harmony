import HarmonyCore
import KwiftDB

/// Arguments of `harmony-search-backfill`: index the next conversations of
/// one account.
struct SearchBackfillStep: Codable, Sendable {
  var owner: String
}

/// The body of `harmony-search-backfill` (docs/DATA.md, Search).
enum SearchBackfillMutations {
  /// Conversations indexed by one step, so no step holds the leader long.
  static let conversationsPerStep = 20

  /// Indexes the account's next conversations in id order and records how
  /// far it got. Answers whether every conversation is indexed. Writing a
  /// term again is a no-op, so a step that runs twice changes nothing.
  static func step(_ rows: HarmonyRows, _ step: SearchBackfillStep) async throws -> Bool {
    var progress = try await rows.find(SearchBackfillRecord.Key(owner: step.owner))
      ?? SearchBackfillRecord(owner: step.owner)
    guard !progress.done else { return true }
    var conditions: [Condition] = [.equals("owner", step.owner)]
    if let after = progress.after {
      conditions.append(.compare(Comparison(column: "conversation", relation: .greater, value: .text(after))))
    }
    let conversations = try await rows.all(
      ConversationRecord.self, where: conditions, orderedBy: [Order(column: "conversation")],
      limit: conversationsPerStep)
    for conversation in conversations {
      let messages = try await rows.all(
        MessageRecord.self,
        where: [.equals("owner", step.owner), .equals("conversation", conversation.conversation)])
      for message in messages { try await rows.reindex(from: nil, to: message) }
    }
    progress.after = conversations.last?.conversation ?? progress.after
    progress.done = conversations.count < conversationsPerStep
    try await rows.save(progress)
    return progress.done
  }
}
