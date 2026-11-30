import Foundation
import HarmonyCore

/// Prints what changes in a conversation's messages as it happens: a new
/// message's header, streamed text and thinking as they grow, each tool call
/// with its input when it starts and its output or error when it ends, and a
/// message's failure (docs/CLI.md, Live debugging).
///
/// It remembers how much of each message it has printed, so each snapshot
/// prints only what is new.
struct ReplyPrinter {
  /// How much of one message has been printed.
  private struct Printed {
    var text = 0
    var thinking = 0
    var startedCalls: Set<String> = []
    var endedCalls: Set<String> = []
    var ended = false
  }

  private var printed: [String: Printed] = [:]
  private var atLineStart = true
  /// With `--json`, each changed message is printed whole as one JSON line.
  private let json: Bool

  /// A printer that treats `baseline` as already printed.
  init(baseline: [MessageRecord], json: Bool) {
    self.json = json
    for message in baseline {
      printed[message.message] = Printed(
        text: message.text.count, thinking: message.thinking?.count ?? 0,
        startedCalls: Set(message.parts.map(\.call)),
        endedCalls: Set(message.parts.filter { $0.state != .running }.map(\.call)),
        ended: message.state != .streaming)
    }
  }

  /// Prints what `messages` hold that has not been printed yet.
  mutating func show(_ messages: [MessageRecord]) throws {
    for message in messages.sorted(by: { ($0.created, $0.message) < ($1.created, $1.message) }) {
      try show(message)
    }
  }

  private mutating func show(_ message: MessageRecord) throws {
    let isNew = printed[message.message] == nil
    var state = printed[message.message] ?? Printed()
    defer { printed[message.message] = state }
    if json {
      let changed = isNew || message.text.count != state.text || (message.thinking?.count ?? 0) != state.thinking
        || Set(message.parts.map(\.call)) != state.startedCalls
        || Set(message.parts.filter { $0.state != .running }.map(\.call)) != state.endedCalls
        || (message.state != .streaming) != state.ended
      guard changed else { return }
      state = Printed(
        text: message.text.count, thinking: message.thinking?.count ?? 0,
        startedCalls: Set(message.parts.map(\.call)),
        endedCalls: Set(message.parts.filter { $0.state != .running }.map(\.call)),
        ended: message.state != .streaming)
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      write(String(decoding: try encoder.encode(message), as: UTF8.self) + "\n")
      return
    }
    if isNew {
      let model = message.model.map { " \($0.provider)/\($0.model)" } ?? ""
      line("── \(message.role.rawValue) \(message.message)\(model)")
    }
    if let thinking = message.thinking, thinking.count > state.thinking {
      if state.thinking == 0 { line("[thinking]") }
      write(String(thinking.dropFirst(state.thinking)))
      state.thinking = thinking.count
    }
    for part in message.parts {
      // An event the reply took (docs/DATA.md, Conversation events).
      if let event = part.event {
        if state.startedCalls.insert(part.call).inserted {
          state.endedCalls.insert(part.call)
          line("[event \(event.kind.rawValue)]\n\(event.text)")
        }
        continue
      }
      if !state.startedCalls.contains(part.call) {
        state.startedCalls.insert(part.call)
        line("[tool \(part.tool) \(part.call)]" + (part.purpose.map { " \($0)" } ?? ""))
        line("input:\n\(part.input)")
      }
      if part.state != .running, !state.endedCalls.contains(part.call) {
        state.endedCalls.insert(part.call)
        line("[tool \(part.call) \(part.state.rawValue)]")
        if let output = part.output { line("output:\n\(output)") }
        if let error = part.error { line("error:\n\(error)") }
      }
    }
    if message.text.count > state.text {
      if !atLineStart, state.text == 0 { line("") }
      write(String(message.text.dropFirst(state.text)))
      state.text = message.text.count
    }
    if message.state != .streaming, !state.ended {
      state.ended = true
      if message.role == .assistant { line("[\(message.state.rawValue)]") }
      if let failure = message.failure { line("[failure] \(failure)") }
    }
  }

  /// Writes `text` on a line of its own.
  private mutating func line(_ text: String) {
    if !atLineStart { write("\n") }
    write(text + "\n")
  }

  private mutating func write(_ text: String) {
    guard !text.isEmpty else { return }
    FileHandle.standardOutput.write(Data(text.utf8))
    atLineStart = text.hasSuffix("\n")
  }
}
