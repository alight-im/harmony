/// `harmony-steer`: a message for a working conversation's next step
/// (docs/DATA.md, Sub-agents, Steering).
public struct SteerMessage: Codable, Sendable, Equatable {
  public var conversation: String
  public var text: String
  public var at: Int64

  public init(conversation: String, text: String, at: Int64) {
    self.conversation = conversation
    self.text = text
    self.at = at
  }
}

/// `harmony-subagents`: one conversation's sub-agents.
public struct SubagentsTarget: Codable, Sendable, Equatable {
  public var conversation: String

  public init(conversation: String) { self.conversation = conversation }
}
