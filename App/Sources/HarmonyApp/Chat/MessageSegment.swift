import Foundation
import HarmonyClient
import HarmonyCore

/// A run of consecutive tool calls in a reply.
struct ToolRun: Identifiable, Equatable {
  /// The run's position among the reply's segments.
  var id: Int
  var calls: [MessagePart]
}

/// One piece of an assistant reply, in the order it happened: text, an
/// artifact card, or a run of tool calls.
enum MessageSegment {
  case text(String)
  case artifact(ArtifactView)
  case tools(ToolRun)

  /// Splits `message` into segments.
  ///
  /// A finished reply keeps the order the model produced (`blocks`). While it
  /// streams the blocks are not written yet, so its tool calls come first and
  /// the text so far after them.
  static func build(_ message: ChatMessage) -> [MessageSegment] {
    var segments: [MessageSegment] = []
    var run: [MessagePart] = []
    func flush() {
      guard !run.isEmpty else { return }
      segments.append(.tools(ToolRun(id: segments.count, calls: run)))
      run = []
    }
    func add(_ call: MessagePart) {
      if let artifact = ArtifactView.fromToolPart(call) {
        flush()
        segments.append(.artifact(artifact))
      } else {
        run.append(call)
      }
    }
    func addText(_ text: String) {
      guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
      flush()
      segments.append(.text(text))
    }

    let blocks = message.record.blocks
    if blocks.contains(where: { $0.kind != .reasoning }) {
      let byCall = Dictionary(message.parts.map { ($0.call, $0) }, uniquingKeysWith: { first, _ in first })
      var used: Set<String> = []
      for block in blocks {
        switch block.kind {
        case .text: addText(block.text ?? "")
        case .call:
          if let id = block.call, let part = byCall[id], used.insert(id).inserted { add(part) }
        case .reasoning: break
        }
      }
      for part in message.parts where !used.contains(part.call) { add(part) }
    } else {
      message.parts.forEach(add)
      addText(message.text)
    }
    flush()
    return segments
  }
}

/// The wording of a run of tool calls.
extension ToolRun {
  /// Whether a call is still running, else whether one failed.
  var status: ToolCallState {
    if calls.contains(where: { $0.state == .running }) { return .running }
    if calls.contains(where: { $0.state == .failed }) { return .failed }
    return .completed
  }

  /// "Ran 2 commands", "Used 3 tools" and so on.
  var title: String {
    let verbs = Set(calls.map(\.verb))
    let count = calls.count
    guard verbs.count == 1, let verb = verbs.first, verb != .tool else {
      return "Used \(count) tools"
    }
    return "\(verb.past) \(count) \(count == 1 ? verb.noun : verb.plural)"
  }
}
