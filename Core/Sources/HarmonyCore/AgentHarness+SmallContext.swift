import AI
import Foundation

/// Fitting a request into a small model's context (docs/apps Data, Custom
/// endpoints): only the newest turns go, without tool calls, results or
/// thinking. The saved transcript keeps everything.
extension AgentHarness {
  /// A token per three UTF-8 bytes: it errs high, so a request judged to fit
  /// does.
  static func smallContextEstimate(_ text: String) -> Int { text.utf8.count / 3 + 1 }

  /// What an image is taken to cost.
  private static let imageTokens = 1_000

  /// The newest of `messages` that fit a context of `tokens` beside
  /// `instructions`, leaving a quarter of it, at least 256 tokens, for the
  /// answer. The first kept message is the person's.
  ///
  /// - Throws: ``AgentHarnessError/messageTooLong(tokens:)`` when not even
  ///   the newest message fits.
  static func fitting(_ messages: [AI.Message], instructions: String, tokens: Int) throws -> [AI.Message] {
    var budget = tokens - max(256, tokens / 4) - smallContextEstimate(instructions)
    // Only the words of each turn: no tools are offered, so their calls and
    // results would mean nothing.
    let spoken = messages.compactMap { message -> AI.Message? in
      switch message {
      case .user:
        return message
      case .assistant(let output):
        let words = output.filter { if case .text(let part) = $0 { !part.text.isEmpty } else { false } }
        return words.isEmpty ? nil : .assistant(words)
      case .toolResults:
        return nil
      }
    }
    // Each message is costed by itself, newest first, and only what is kept
    // is joined: a message too long to keep never takes a later one with it.
    var newest: [AI.Message] = []
    for message in spoken.reversed() {
      let cost = cost(of: message)
      guard cost <= budget else { break }
      budget -= cost
      newest.append(message)
    }
    var kept: [AI.Message] = []
    for message in newest.reversed() {
      switch (kept.last, message) {
      case (nil, .assistant): continue
      case (.user(let before)?, .user(let inputs)): kept[kept.count - 1] = .user(before + inputs)
      case (.assistant(let before)?, .assistant(let words)): kept[kept.count - 1] = .assistant(before + words)
      default: kept.append(message)
      }
    }
    guard !kept.isEmpty else { throw AgentHarnessError.messageTooLong(tokens: tokens) }
    return kept
  }

  static func cost(of message: AI.Message) -> Int {
    // The role and framing of a message.
    let framing = 8
    switch message {
    case .user(let inputs):
      return inputs.reduce(framing) { total, input in
        switch input {
        case .text(let part): total + smallContextEstimate(part.text)
        case .image: total + imageTokens
        case .audio(let part): total + part.data.count / 3
        case .video(let part): total + part.data.count / 3
        case .file(let part): total + part.data.count / 3
        }
      }
    case .assistant(let output):
      return output.reduce(framing) { total, part in
        guard case .text(let text) = part else { return total }
        return total + smallContextEstimate(text.text)
      }
    case .toolResults:
      return 0
    }
  }
}
