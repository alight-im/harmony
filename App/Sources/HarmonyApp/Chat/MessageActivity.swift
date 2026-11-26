import HarmonyClient
import HarmonyCore

/// The one-line summary above an assistant reply: what it thought and which
/// tools it used.
struct MessageActivity: Equatable {
  /// The reasoning text so far.
  var thinking: String
  /// The tool calls, in order.
  var calls: [MessagePart]
  /// Whether the reply is still being worked on.
  var working: Bool

  /// Whether there is nothing to show.
  var isEmpty: Bool { !working && !hasDetails }
  /// Whether there is something to open.
  var hasDetails: Bool { !thinking.isEmpty || !calls.isEmpty }
  /// Whether a tool failed.
  var hasFailure: Bool { !working && calls.contains { $0.state == .failed } }

  /// "Thinking, using 2 tools", "Thought", "Used 1 tool" and so on.
  var title: String {
    let tools = calls.count == 1 ? "1 tool" : "\(calls.count) tools"
    if working {
      return calls.isEmpty ? "Thinking" : "Thinking, using \(tools)"
    }
    if thinking.isEmpty {
      return "Used \(tools)"
    }
    return calls.isEmpty ? "Thought" : "Thought, used \(tools)"
  }

  /// The activity of `message`. While streaming, a long reasoning shows only its tail.
  init(message: ChatMessage) {
    let thinking = message.thinking ?? ""
    self.calls = message.parts
    let streaming = message.isStreaming
    working =
      streaming && (!thinking.isEmpty || !message.parts.isEmpty || message.text.isEmpty)
    self.thinking = streaming && thinking.count > 2_000 ? "...\n" + thinking.suffix(2_000) : thinking
  }

  /// Creates an activity from its parts.
  init(thinking: String, calls: [MessagePart], working: Bool) {
    self.thinking = thinking
    self.calls = calls
    self.working = working
  }
}
