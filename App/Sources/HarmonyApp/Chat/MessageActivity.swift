import HarmonyClient
import HarmonyCore

/// The one-line summary of a group of a reply's activity: what the model
/// thought and which tools it used.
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

  /// The activity of one group of a reply. While the reply streams, a long
  /// reasoning shows only its tail.
  ///
  /// - Parameters:
  ///   - group: The group, or nil for a reply that has not started one yet.
  ///   - working: Whether the model is still working on this group.
  ///   - streaming: Whether the reply is still being written.
  init(group: MessageActivityGroup?, working: Bool, streaming: Bool) {
    let thinking = group?.thinking ?? ""
    self.calls = group?.calls ?? []
    self.working = working
    self.thinking = streaming && thinking.count > 2_000 ? "...\n" + thinking.suffix(2_000) : thinking
  }

  /// Creates an activity from its parts.
  init(thinking: String, calls: [MessagePart], working: Bool) {
    self.thinking = thinking
    self.calls = calls
    self.working = working
  }
}
