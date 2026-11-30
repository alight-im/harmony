/// `harmony-steering-take`: a working conversation whose steering its reply
/// reads (docs/DATA.md, Sub-agents, Steering).
struct ConversationSteeringTake: Codable, Sendable {
  var owner: String
  var conversation: String
}

/// `harmony-agent-report`: a sub-agent's ended reply, for its parent, as a
/// `subagent-report` event (docs/DATA.md, Sub-agents, Reporting).
struct SubagentReport: Codable, Sendable {
  var owner: String
  /// The parent conversation.
  var parent: String
  /// The sub-agent's id, the first 8 characters of its conversation's.
  var agent: String
  var text: String
  /// Whether the sub-agent's reply failed.
  var failed: Bool
  /// The event's id.
  var event: String
  var at: Int64
}
