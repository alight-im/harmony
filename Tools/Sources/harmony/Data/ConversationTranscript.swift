import Foundation
import HarmonyCore

/// A conversation and its messages, as `harmony get conversation` prints it:
/// each message with its text, thinking, every tool call's input, output and
/// error in the order the model made them, and its failure.
struct ConversationTranscript: Encodable, Sendable {
  var conversation: ConversationRecord
  var messages: [MessageRecord]

  /// The messages on the conversation's active branch, oldest first, or all
  /// of them when `allBranches` is set or there is no active leaf.
  init(conversation: ConversationRecord, messages: [MessageRecord], allBranches: Bool) {
    self.conversation = conversation
    let ordered = messages.sorted { ($0.created, $0.message) < ($1.created, $1.message) }
    guard !allBranches, let leaf = conversation.activeLeaf else {
      self.messages = ordered
      return
    }
    let byID = Dictionary(ordered.map { ($0.message, $0) }, uniquingKeysWith: { first, _ in first })
    var branch: [MessageRecord] = []
    var next: String? = leaf
    while let id = next, let message = byID[id] {
      branch.append(message)
      next = message.parent
    }
    // A leaf the replica does not hold yet: show everything rather than nothing.
    self.messages = branch.isEmpty ? ordered : branch.reversed()
  }

  /// The transcript as text for people.
  var text: String {
    var lines = [conversation.summaryLine]
    if let folder = conversation.folder { lines.append("folder: \(folder)  device: \(conversation.device ?? "cloud")") }
    if let tools = conversation.loadedTools, !tools.isEmpty { lines.append("loaded tools: \(tools.joined(separator: ", "))") }
    if let failure = conversation.failure { lines.append("failure: \(failure)") }
    for message in messages {
      lines.append("")
      lines.append(message.transcriptText)
    }
    return lines.joined(separator: "\n")
  }
}

extension ConversationRecord {
  /// One line: id, kind, run state, last update and title.
  var summaryLine: String {
    let model = modelRoute.map { " \($0.provider)/\($0.model)" } ?? ""
    return "\(conversation)  \(kind.rawValue)  \(runState.rawValue)  \(updated.timestampText)\(model)  \(displayTitle)"
  }
}

extension MessageRecord {
  /// The message's header and body: its blocks in order when it has them,
  /// else its thinking, tool calls and text.
  var transcriptText: String {
    let model = model.map { " \($0.provider)/\($0.model)" } ?? ""
    var lines = ["── \(role.rawValue) \(message) \(state.rawValue) \(created.timestampText)\(model)"]
    let parts = Dictionary(self.parts.map { ($0.call, $0) }, uniquingKeysWith: { first, _ in first })
    var shown = Set<String>()
    if blocks.isEmpty {
      if let thinking, !thinking.isEmpty { lines.append("[thinking]\n\(thinking)") }
      lines += self.parts.map(\.transcriptText)
      if !text.isEmpty { lines.append(text) }
    } else {
      for block in blocks {
        switch block.kind {
        case .text:
          if let text = block.text, !text.isEmpty { lines.append(text) }
        case .reasoning:
          if let text = block.text, !text.isEmpty { lines.append("[thinking]\n\(text)") }
        case .call:
          guard let call = block.call, let part = parts[call] else { continue }
          shown.insert(call)
          lines.append(part.transcriptText)
        }
      }
      lines += self.parts.filter { !shown.contains($0.call) }.map(\.transcriptText)
    }
    if let failure { lines.append("[failed] \(failure)") }
    return lines.joined(separator: "\n")
  }
}

extension MessagePart {
  /// The call's tool, state, input, output and error.
  var transcriptText: String {
    // An event the reply took (docs/DATA.md, Conversation events).
    if let event { return "[event \(event.kind.rawValue) \(event.event)]\n\(event.text)" }
    var lines = ["[tool \(tool) \(call) \(state.rawValue)]" + (purpose.map { " \($0)" } ?? "")]
    lines.append("input:\n\(input)")
    if let output { lines.append("output:\n\(output)") }
    if let error { lines.append("error:\n\(error)") }
    return lines.joined(separator: "\n")
  }
}
