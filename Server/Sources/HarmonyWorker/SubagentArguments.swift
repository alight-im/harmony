/// `harmony-steering-take`: a working conversation whose steering its reply
/// reads (docs/DATA.md, Sub-agents, Steering).
struct ConversationSteeringTake: Codable, Sendable {
  var owner: String
  var conversation: String
}

/// `harmony-agent-report`: a sub-agent's ended reply, for its parent
/// (docs/DATA.md, Sub-agents, Reporting).
struct SubagentReport: Codable, Sendable {
  var owner: String
  /// The parent conversation.
  var parent: String
  var text: String
  /// Ids for the message and reply command, used when the parent is idle.
  var command: String
  var message: String
  var at: Int64
}
