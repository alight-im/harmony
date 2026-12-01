import HarmonyCore

/// The worker's side of sub-agents (docs/DATA.md, Sub-agents).
enum SubagentWorkerMutations {
  /// Answers a conversation's steering, oldest first, and clears it.
  static func takeSteering(_ rows: HarmonyRows, _ take: ConversationSteeringTake) async throws -> [String] {
    guard var record = try await rows.find(ConversationRecord.Key(owner: take.owner, conversation: take.conversation)),
      let steering = record.steering, !steering.isEmpty
    else { return [] }
    record.steering = nil
    try await rows.save(record)
    return steering
  }

  /// Reports a sub-agent's ended reply to its parent: as steering while the
  /// parent works, else as its next message, which starts its next reply.
  /// Answers false when the parent is gone.
  static func report(_ rows: HarmonyRows, _ report: SubagentReport) async throws -> Bool {
    guard var parent = try await rows.find(ConversationRecord.Key(owner: report.owner, conversation: report.parent)) else {
      return false
    }
    guard parent.runState == .idle else {
      parent.steering = (parent.steering ?? []) + [report.text]
      parent.updated = report.at
      try await rows.save(parent)
      return true
    }
    _ = try await SendMutations.record(
      SendMessage(
        command: report.command, conversation: report.parent, message: report.message, parent: parent.activeLeaf,
        text: report.text, at: report.at),
      owner: report.owner, rows: rows)
    return true
  }
}
