/// `harmony-steer`: a message sent into a working conversation's reply
/// (docs/DATA.md, Steering).
public struct SteerMessage: Codable, Sendable, Equatable {
  public var conversation: String
  public var text: String
  public var at: Int64
  /// The message's id, made by the sender; nil from senders before ids,
  /// whose message takes one made from `at`.
  public var message: String?
  /// Whether it goes in at once: the tool the reply waits on (a script, a
  /// sub-agent wait) becomes a background job and the model reads it now.
  /// False waits for the reply's next step. Nil is true.
  public var interrupts: Bool?

  public init(conversation: String, text: String, at: Int64, message: String? = nil, interrupts: Bool? = nil) {
    self.conversation = conversation
    self.text = text
    self.at = at
    self.message = message
    self.interrupts = interrupts
  }

  /// Whether it goes in at once (``interrupts``, true by default).
  public var isInterrupting: Bool { interrupts ?? true }
}

/// `harmony-subagents`: one conversation's sub-agents.
public struct SubagentsTarget: Codable, Sendable, Equatable {
  public var conversation: String

  public init(conversation: String) { self.conversation = conversation }
}
