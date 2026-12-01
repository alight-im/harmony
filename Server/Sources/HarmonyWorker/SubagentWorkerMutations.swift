import HarmonyCore

/// The worker's side of sub-agents and of the events a reply takes
/// (docs/DATA.md, Sub-agents; Conversation events).
enum SubagentWorkerMutations {
  /// Answers a conversation's waiting events, oldest first, and clears
  /// them: `steering` an older server wrote comes first, as messages.
  static func takeSteering(_ rows: HarmonyRows, _ take: ConversationSteeringTake) async throws -> [ConversationEvent] {
    guard var record = try await rows.find(ConversationRecord.Key(owner: take.owner, conversation: take.conversation)) else {
      return []
    }
    let legacy = (record.steering ?? []).enumerated().map { index, text in
      ConversationEvent(event: "steering-\(record.updated)-\(index)", kind: .message, text: text, at: record.updated)
    }
    let events = legacy + (record.events ?? [])
    guard !events.isEmpty else { return [] }
    record.steering = nil
    record.events = nil
    try await rows.save(record)
    return events
  }

  /// Answers whether a waiting event asks the reply's waiting tool to step
  /// aside now (docs/DATA.md, Steering).
  static func interrupting(_ record: ConversationRecord?) -> Bool {
    record?.events?.contains(where: \.isInterrupting) == true || record?.steering?.isEmpty == false
  }

  /// Reports a sub-agent's ended reply to its parent as an event: taken at
  /// the parent's next step while it works, else starting it. Answers false
  /// when the parent is gone.
  static func report(_ rows: HarmonyRows, _ report: SubagentReport) async throws -> Bool {
    let event = ConversationEvent(
      event: report.event, kind: .subagentReport, source: report.agent, text: report.text,
      failed: report.failed ? true : nil, at: report.at)
    return try await ConversationEventDelivery.deliver(event, to: report.parent, owner: report.owner, rows: rows)
  }
}
