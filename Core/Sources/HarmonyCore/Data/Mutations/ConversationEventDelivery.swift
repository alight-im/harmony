import KwiftDB

/// Delivers a ``ConversationEvent`` to a conversation (docs/DATA.md,
/// Conversation events). The mutations of every source use it: steering,
/// sub-agent reports, monitor scripts and workspace syncs.
///
/// - A working conversation (a reply queued or running) keeps it in
///   `events`, and its reply takes it at its next step, or at once when it
///   interrupts a waiting tool.
/// - An idle conversation shows it in a `system` message after its last
///   message. An event that wakes starts its next step: a reply answers the
///   `system` message. One that does not wake also waits in `events`,
///   marked shown, for the next step whatever starts it.
public enum ConversationEventDelivery {
  /// The most characters a conversation keeps of one monitor's waiting
  /// output: older lines go first.
  public static let monitorOutputLimit = 8_000

  /// Delivers `event` to `conversation` of `owner`.
  ///
  /// - Returns: False when the conversation is gone.
  @discardableResult
  public static func deliver(
    _ event: ConversationEvent, to conversation: String, owner: String, rows: HarmonyRows
  ) async throws -> Bool {
    guard var record = try await rows.find(ConversationRecord.Key(owner: owner, conversation: conversation)) else {
      return false
    }
    // A sub-agent whose chat, or one above it, was deleted answers nobody:
    // nothing wakes it again.
    var above = record.parent
    for _ in 0..<TunnelCallRequester.deepestParent {
      guard let parent = above else { break }
      guard let found = try await rows.find(ConversationRecord.Key(owner: owner, conversation: parent)) else {
        return false
      }
      above = found.parent
    }
    if record.runState != .idle {
      record.events = adding(event, to: record.events ?? [])
      record.updated = max(record.updated, event.at)
      try await rows.save(record)
      return true
    }
    if event.kind.wakes {
      let pending = record.events ?? []
      try await start(pending + [event], identifiedBy: event, in: &record, rows: rows)
      record.events = nil
    } else {
      try await show(event, in: &record, rows: rows)
      var waiting = event
      waiting.displayed = true
      record.events = adding(waiting, to: record.events ?? [])
    }
    record.updated = max(record.updated, event.at)
    try await rows.save(record)
    return true
  }

  /// Settles events that arrived after the reply's final read. Called in the
  /// same transaction that makes the conversation idle, so delivery cannot
  /// race the transition between a working and an idle conversation.
  public static func settlePending(in record: inout ConversationRecord, rows: HarmonyRows) async throws {
    let legacy = (record.steering ?? []).enumerated().map { index, text in
      ConversationEvent(event: "steering-\(record.updated)-\(index)", kind: .message, text: text, at: record.updated)
    }
    var events = legacy + (record.events ?? [])
    guard !events.isEmpty else { return }
    if let waking = events.first(where: { $0.kind.wakes }) {
      try await start(events, identifiedBy: waking, in: &record, rows: rows)
      record.events = nil
      record.steering = nil
    } else {
      for index in events.indices where events[index].displayed != true {
        try await show(events[index], in: &record, rows: rows)
        events[index].displayed = true
      }
      record.events = events
    }
  }

  /// `events` with `event` added: a monitor's output joins its waiting
  /// output, cut to its newest ``monitorOutputLimit`` characters.
  static func adding(_ event: ConversationEvent, to events: [ConversationEvent]) -> [ConversationEvent] {
    var events = events
    if event.kind == .monitorOutput,
      let index = events.indices.last,
      events[index].kind == .monitorOutput,
      events[index].source == event.source,
      events[index].displayed == event.displayed
    {
      events[index].text = joinedOutput(events[index].text, event.text)
      events[index].at = event.at
    } else {
      events.append(event)
    }
    return events
  }

  /// Two pieces of a monitor's output as one, its newest characters kept.
  static func joinedOutput(_ earlier: String, _ later: String) -> String {
    let joined = earlier + "\n" + later
    guard joined.count > monitorOutputLimit else { return joined }
    return "[… earlier lines cut …]\n" + joined.suffix(monitorOutputLimit)
  }

  /// The `system` message showing `event` after the conversation's last
  /// message, answered by a new reply.
  private static func start(
    _ events: [ConversationEvent], identifiedBy event: ConversationEvent,
    in record: inout ConversationRecord, rows: HarmonyRows
  ) async throws {
    let message = messageID(for: event)
    guard try await rows.find(MessageRecord.Key(owner: record.owner, conversation: record.conversation, message: message)) == nil else {
      return  // Delivered already: a repeated call changes nothing.
    }
    let text = events.map(\.text).joined(separator: "\n\n")
    try await rows.save(MessageRecord(
      owner: record.owner, conversation: record.conversation, message: message, parent: record.activeLeaf,
      role: .system, text: text, parts: events.map { MessagePart(event: $0) }, state: .sent,
      created: event.at, updated: event.at))
    try await rows.save(CommandRecord(
      owner: record.owner, command: "reply:" + message, kind: .reply, conversation: record.conversation,
      message: message, modelRoute: record.modelRoute, thinking: record.thinking, created: event.at, updated: event.at))
    record.runState = .queued
    record.activeLeaf = message
  }

  /// Shows `event` in the `system` message the conversation ends with when
  /// no reply answered it yet, else in a new one after its last message.
  private static func show(_ event: ConversationEvent, in record: inout ConversationRecord, rows: HarmonyRows) async throws {
    if let leaf = record.activeLeaf,
      var last = try await rows.find(MessageRecord.Key(owner: record.owner, conversation: record.conversation, message: leaf)),
      last.role == .system
    {
      if event.kind == .monitorOutput,
        let index = last.parts.indices.last,
        last.parts[index].event?.kind == .monitorOutput,
        last.parts[index].event?.source == event.source,
        var shown = last.parts[index].event
      {
        shown.text = joinedOutput(shown.text, event.text)
        shown.at = event.at
        last.parts[index] = MessagePart(event: shown)
      } else {
        last.parts.append(MessagePart(event: event))
      }
      last.text = last.parts.compactMap(\.event?.text).joined(separator: "\n\n")
      last.updated = event.at
      try await rows.save(last)
      return
    }
    let message = messageID(for: event)
    try await rows.save(MessageRecord(
      owner: record.owner, conversation: record.conversation, message: message, parent: record.activeLeaf,
      role: .system, text: event.text, parts: [MessagePart(event: event)], state: .sent,
      created: event.at, updated: event.at))
    record.activeLeaf = message
  }

  /// The id of the `system` message an event starts: made from the event's,
  /// so delivering it twice makes one message.
  static func messageID(for event: ConversationEvent) -> String { "event:" + event.event }
}
