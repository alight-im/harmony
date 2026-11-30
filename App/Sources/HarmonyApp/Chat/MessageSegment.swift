import Foundation
import HarmonyClient
import HarmonyCore

/// One piece of an assistant reply, in the order it happened: text the model
/// wrote, an artifact card, a group of its activity (thinking and tool
/// calls), events it took (docs/DATA.md, Conversation events), or a message
/// the person sent into it.
enum MessageSegment {
  case text(String)
  case artifact(ArtifactView)
  case activity(MessageActivityGroup)
  /// Events that arrived together: one row of their own, never part of an
  /// activity row.
  case events([ConversationEvent])
  /// A message sent into the running reply, shown as the person's bubble
  /// where the model read it.
  case steer(ConversationEvent)

  /// Splits `message` into segments, in the order the model produced its
  /// blocks.
  ///
  /// Consecutive thinking and tool calls form one activity group; text, or
  /// an artifact card, closes it, and the activity after it starts the next.
  /// A streaming reply's blocks are completed with what has streamed since
  /// they were written (`MessageRecord.streamedBlocks`), so the order is the
  /// same while it streams and once it has finished. A reply written before
  /// replies kept blocks shows its thinking and calls first, then its text.
  static func build(_ message: ChatMessage) -> [MessageSegment] {
    var builder = Builder()
    let blocks = message.record.streamedBlocks
    if blocks.isEmpty {
      builder.addThinking(message.thinking ?? "")
      message.parts.forEach { builder.add($0) }
      builder.addText(message.text)
    } else {
      let byCall = Dictionary(message.parts.map { ($0.call, $0) }, uniquingKeysWith: { first, _ in first })
      var used: Set<String> = []
      for block in blocks {
        switch block.kind {
        case .text: builder.addText(block.text ?? "")
        case .reasoning: builder.addThinking(block.text ?? "")
        case .call:
          if let id = block.call, let part = byCall[id], used.insert(id).inserted { builder.add(part) }
        }
      }
      for part in message.parts where !used.contains(part.call) { builder.add(part) }
    }
    return builder.finish()
  }

  /// The segments of a `system` message: only its events, which share
  /// rows as in a reply (docs/DATA.md, Conversation events).
  static func build(events parts: [MessagePart]) -> [MessageSegment] {
    var builder = Builder()
    parts.filter { $0.event?.displayed != true }.forEach { builder.add($0) }
    return builder.finish()
  }

  /// Gathers segments, keeping the open activity group until something
  /// shown closes it.
  private struct Builder {
    var segments: [MessageSegment] = []
    var thinking: [String] = []
    var calls: [MessagePart] = []
    var events: [ConversationEvent] = []

    mutating func addThinking(_ text: String) {
      guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
      closeEvents()
      thinking.append(text)
    }

    mutating func add(_ call: MessagePart) {
      if let event = call.event {
        closeGroup()
        if event.kind == .message {
          closeEvents()
          segments.append(.steer(event))
        } else {
          events.append(event)
        }
        return
      }
      closeEvents()
      if let artifact = ArtifactView.fromToolPart(call) {
        closeGroup()
        segments.append(.artifact(artifact))
      } else {
        calls.append(call)
      }
    }

    mutating func addText(_ text: String) {
      guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
      closeGroup()
      closeEvents()
      segments.append(.text(text))
    }

    mutating func finish() -> [MessageSegment] {
      closeGroup()
      closeEvents()
      return segments
    }

    /// Ends the events that arrived together: one row for all of them.
    private mutating func closeEvents() {
      guard !events.isEmpty else { return }
      segments.append(.events(events))
      events = []
    }

    private mutating func closeGroup() {
      guard !thinking.isEmpty || !calls.isEmpty else { return }
      segments.append(
        .activity(MessageActivityGroup(id: segments.count, thinking: thinking.joined(separator: "\n\n"), calls: calls)))
      thinking = []
      calls = []
    }
  }
}
