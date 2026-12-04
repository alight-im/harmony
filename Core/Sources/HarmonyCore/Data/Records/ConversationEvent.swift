/// Something that reaches a conversation's model while it works, or while it
/// waits, that is not a turn of its own (docs/DATA.md, Conversation events):
/// a message the person (or a sub-agent's main agent) sends into a running
/// reply, a sub-agent's report, a monitor script's output or its end, a
/// workspace sync's result.
///
/// Waiting events are kept in the conversation's `events`; the reply takes
/// them at its next step. Shown, an event is a part of the reply that took
/// it (``MessagePart/event``), or of a `system` message when it arrived
/// while the conversation was idle.
public struct ConversationEvent: Codable, Sendable, Equatable, Identifiable {
  /// The event's id, unique in its conversation.
  public var event: String
  public var kind: ConversationEventKind
  /// What it is about: a sub-agent's id, a monitor's job; nil for a message.
  public var source: String?
  /// The whole event as the model reads it and its sheet shows it.
  public var text: String
  /// Whether it is a failure the person must see (a sub-agent that failed,
  /// a monitor that threw, a sync with a conflict); nil when not.
  public var failed: Bool?
  /// Whether a reply waiting on a tool steps aside for it at once (its
  /// script or wait becomes a background job); nil when it waits for the
  /// next step (docs/DATA.md, Steering).
  public var interrupts: Bool?
  /// Whether it is already shown in a `system` message, so the reply that
  /// takes it does not show it again; nil when not.
  public var displayed: Bool?
  /// When it arrived, in milliseconds since 1970.
  public var at: Int64

  public var id: String { event }

  public init(
    event: String, kind: ConversationEventKind, source: String? = nil, text: String, failed: Bool? = nil,
    interrupts: Bool? = nil, displayed: Bool? = nil, at: Int64
  ) {
    self.event = event
    self.kind = kind
    self.source = source
    self.text = text
    self.failed = failed
    self.interrupts = interrupts
    self.displayed = displayed
    self.at = at
  }

  /// Whether a tool the reply waits on steps aside for it.
  public var isInterrupting: Bool { interrupts == true }

  /// Whether it is a failure the person must see.
  public var isFailure: Bool { failed == true }

  /// Whether the conversation shows it: a sync that worked is only news to
  /// the model.
  public var isShown: Bool { kind != .workspaceSync || isFailure }
}

/// What a ``ConversationEvent`` is.
public enum ConversationEventKind: String, Codable, Sendable, CaseIterable {
  /// A message sent into a running reply: by the person, or by a
  /// sub-agent's main agent. Shown as the person's bubble.
  case message
  /// A sub-agent's reply ended: its final answer, failure or stop.
  case subagentReport = "subagent-report"
  /// Lines a monitor script showed.
  case monitorOutput = "monitor-output"
  /// A monitor script ended: finished, threw, failed, hit its max time or
  /// was stopped.
  case monitorEnded = "monitor-ended"
  /// The conversation's folder was synced after its turn ended.
  case workspaceSync = "workspace-sync"
  /// The Chat Bot's hourly wake: a turn of its own to research, follow up
  /// and decide whether anything is worth telling the person.
  case checkIn = "check-in"

  /// Whether an idle conversation starts its next step for it. Output lines
  /// and sync results wait for the next step instead, so a chatty monitor
  /// never starts a reply per line and a sync never starts one at all.
  public var wakes: Bool {
    switch self {
    case .message, .subagentReport, .monitorEnded, .checkIn: true
    case .monitorOutput, .workspaceSync: false
    }
  }

  /// What its row in the conversation says, for one event of the kind.
  public var title: String {
    switch self {
    case .message: "Message"
    case .subagentReport: "Sub-agent report landed"
    case .monitorOutput: "Monitor output"
    case .monitorEnded: "Monitor ended"
    case .workspaceSync: "Workspace synced"
    case .checkIn: "Checked in"
    }
  }
}
