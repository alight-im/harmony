import AI
import Foundation
import Kten

/// Fitting each request to a window little larger than what Harmony sends
/// (``AgentContextPolicy/fitsWindow``; docs/apps Data, Custom endpoints).
/// Sizes are counted as ``smallContextEstimate(_:)`` counts them, which errs
/// high, unless the model reported its own count.
extension AgentHarness {
  /// The instructions of the light version: the personality's section with
  /// `memory`'s main profile alone, then what the light version can do, then
  /// how the person wants to be talked to.
  public nonisolated func lightInstructions(
    section: String, memory: AgentMemory?, following wishes: ConversationInstructions? = nil
  ) throws -> String {
    let rendered = try memory.map { memory in
      try promptLibrary.render(
        section: AgentPromptLibrary.lightMemorySection, values: ["profile": memory.promptValues["profile"] ?? ""])
    }
    var instructions = try promptLibrary.render(section: section, values: ["memory": rendered ?? ""])
    instructions += "\n\n" + (try promptLibrary.render(section: AgentPromptLibrary.lightSection, values: [:]))
    if let wishes, !wishes.isEmpty {
      instructions += "\n\n" + (try promptLibrary.render(
        section: AgentPromptLibrary.conversationInstructionsSection, values: wishes.promptValues))
    }
    return instructions
  }

  /// What every request holds beside its messages and summary.
  func requestOverhead(instructions: String, project: String?, tools: [AI.Tool]) throws -> Int {
    let described = try tools.map { tool in
      tool.name + tool.description + String(decoding: try JSONEncoder().encode(tool.inputSchema), as: UTF8.self)
    }.joined()
    return Self.smallContextEstimate(instructions) + Self.smallContextEstimate(project ?? "")
      + Self.smallContextEstimate(described)
  }

  /// What one message costs.
  func tokens(of message: AI.Message) throws -> Int {
    if case .user = message { return Self.cost(of: message) }
    return 8 + Self.smallContextEstimate(try renderTranscript([message], aiBoundary: aiBoundary))
  }

  private func tokens(of messages: some Sequence<AI.Message>) throws -> Int {
    try messages.reduce(0) { try $0 + tokens(of: $1) }
  }

  /// What the next request holds: the count the model reported for the last
  /// one and what was added since its answer began, else every part counted.
  func heldTokens(_ conversation: AgentConversation, overhead: Int) throws -> Int {
    if let reported = conversation.contextTokens,
      let answered = conversation.messages.lastIndex(where: { if case .assistant = $0 { true } else { false } })
    {
      return try reported + tokens(of: conversation.messages[answered...])
    }
    return try overhead + Self.smallContextEstimate(conversation.summary) + tokens(of: conversation.messages)
  }

  /// A fitted window in the estimate's units: where the history compacts, and
  /// the room that leaves for the summary and the messages.
  struct Window {
    var target: Int
    var room: Int
  }

  /// The window of `policy` for `conversation`. A count the model reported
  /// says how far the estimate is off, and the window is measured by it; a
  /// model that says it is `full` is believed over a count that said otherwise.
  /// A prompt estimated to fill the window alone still leaves an eighth of it,
  /// so the history does not compact on every round: the model's own refusal
  /// is what stops a request that is really too long.
  func window(
    _ conversation: AgentConversation, policy: AgentContextPolicy, overhead: Int, full: Bool = false
  ) throws -> Window {
    var scale = 1.0
    if let reported = conversation.contextTokens,
      let answered = conversation.messages.lastIndex(where: { if case .assistant = $0 { true } else { false } })
    {
      let estimated = try overhead + Self.smallContextEstimate(conversation.summary)
        + tokens(of: conversation.messages[..<answered])
      scale = min(1.5, max(0.6, Double(reported) / Double(max(1, estimated))))
    }
    if full { scale = max(1, scale) }
    let target = max(Int(Double(policy.compactAtTokens) / scale), overhead + policy.contextLimitTokens / 8)
    return Window(target: target, room: target - overhead)
  }

  /// `results` of the calls in the last answer, shortened so that together
  /// they take at most a quarter of the room, which a compacted window has
  /// free twice over.
  func fitted(
    _ results: [AI.ToolResult], in conversation: AgentConversation, policy: AgentContextPolicy, overhead: Int
  ) throws -> [AI.ToolResult] {
    let available = max(256, try window(conversation, policy: policy, overhead: overhead).room / 4)
    let sizes = results.map { Self.smallContextEstimate(aiBoundary.display($0.output)) }
    let cap = Self.cap(sizes, within: available)
    return try zip(results, sizes).map { result, size in
      guard size > cap else { return result }
      return AI.ToolResult(
        id: result.id, output: try aiBoundary.sdkValue(.string(Self.shortened(aiBoundary.display(result.output), to: cap))))
    }
  }

  /// The most one of `sizes` may be for all of them to fit in `budget`, the
  /// smaller ones kept whole.
  static func cap(_ sizes: [Int], within budget: Int) -> Int {
    var left = max(0, budget)
    for (index, size) in sizes.sorted().enumerated() {
      let share = left / (sizes.count - index)
      guard size <= share else { return share }
      left -= size
    }
    return Int.max
  }

  /// The start of `text` in about `tokens`, saying that it was cut; with
  /// `keepingEnd`, its end, which an unfinished answer goes on from.
  static func shortened(_ text: String, to tokens: Int, keepingEnd: Bool = false) -> String {
    let bytes = max(0, tokens * 3 - 160)
    guard text.utf8.count > bytes else { return text }
    var kept = String.UnicodeScalarView()
    var used = 0
    let scalars = keepingEnd ? Array(text.unicodeScalars.reversed()) : Array(text.unicodeScalars)
    for scalar in scalars {
      used += UTF8.width(scalar)
      if used > bytes { break }
      kept.append(scalar)
    }
    if keepingEnd {
      return "[The start of this answer was left out to fit.]\n" + String(String.UnicodeScalarView(kept.reversed()))
    }
    return String(kept) + "\n\n[Cut: only the first \(kept.count) of \(text.unicodeScalars.count) characters fit this model.]"
  }

  /// Compacts before a request would pass the policy's target, or with
  /// `force` because the model said it is full. The summary and the newest
  /// messages kept each take at most a quarter of the room, so half of it is
  /// free afterwards. What still does not fit is shortened: tool results and
  /// unfinished answers, never the person's words.
  func compactToFit(
    _ conversation: inout AgentConversation, profile: AgentProfile, round: Int, overhead: Int, force: Bool,
    continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws -> Bool {
    var profile = profile
    let held = try heldTokens(conversation, overhead: overhead)
    let window = try window(conversation, policy: profile.contextPolicy, overhead: overhead, full: force)
    // A reported count is compared with the model's own target.
    let target = conversation.contextTokens == nil ? window.target : profile.contextPolicy.compactAtTokens
    guard force || held >= target || conversation.messages.count > profile.contextPolicy.maximumMessages else {
      return false
    }
    let room = window.room
    profile.contextPolicy.maximumSummaryCharacters = min(
      profile.contextPolicy.maximumSummaryCharacters, max(1_200, room / 4 * 3))
    // Notes of Harmony's own that belong to the answer before them.
    let notes = [
      try promptLibrary.render(section: AgentPromptLibrary.cutOffContinueSection, values: [:]),
      Self.commentaryReminder,
    ]
    let messages = conversation.messages
    let starts = messages.indices.dropFirst().filter { index in
      switch messages[index] {
      case .assistant: true
      case .user(let parts):
        !parts.contains { if case .text(let part) = $0 { notes.contains(part.text) } else { false } }
      case .toolResults: false
      }
    }
    var after: [Int] = Array(repeating: 0, count: messages.count + 1)
    for index in messages.indices.reversed() { after[index] = try after[index + 1] + tokens(of: messages[index]) }
    let budget = room / (force ? 8 : 4)
    var changed = false
    if let split = starts.first(where: { after[$0] <= budget }) ?? starts.last,
      // Never a summary of the note a summary left, nor one that would free
      // next to nothing.
      !(split == 1 && messages.first == .user(text: Self.continuingNote)),
      force || after[0] - after[split] >= room / 8
    {
      try await summarize(
        &conversation, upTo: split, continuing: !Self.isUserMessage(messages[split]), profile: profile, round: round,
        continuation: continuation)
      changed = true
    }
    if try shorten(&conversation.messages, within: room / (force ? 4 : 2)) {
      conversation.contextTokens = nil
      conversation.updatedAt = .now
      changed = true
    }
    return changed
  }

  /// Shortens tool results and answers until `messages` fit `budget`.
  private func shorten(_ messages: inout [AI.Message], within budget: Int) throws -> Bool {
    var total = 0
    var sizes: [Int] = []
    for message in messages {
      total += try tokens(of: message)
      switch message {
      case .toolResults(let results):
        sizes += results.map { Self.smallContextEstimate(aiBoundary.display($0.output)) }
      case .assistant(let output):
        sizes += output.compactMap { if case .text(let part) = $0 { Self.smallContextEstimate(part.text) } else { nil } }
      case .user:
        break
      }
    }
    guard total > budget else { return false }
    let cap = max(64, Self.cap(sizes, within: budget - (total - sizes.reduce(0, +))))
    guard sizes.contains(where: { $0 > cap }) else { return false }
    messages = try messages.map { message in
      switch message {
      case .toolResults(let results):
        return .toolResults(try results.map { result in
          let text = aiBoundary.display(result.output)
          guard Self.smallContextEstimate(text) > cap else { return result }
          return AI.ToolResult(id: result.id, output: try aiBoundary.sdkValue(.string(Self.shortened(text, to: cap))))
        })
      case .assistant(let output):
        return .assistant(output.map { part in
          guard case .text(let text) = part, Self.smallContextEstimate(text.text) > cap else { return part }
          return .text(AI.TextPart(Self.shortened(text.text, to: cap, keepingEnd: true)))
        })
      case .user:
        return message
      }
    }
    return true
  }

  /// Whether `error` is a request refused as more than the model holds.
  static func isOverflow(_ error: any Error) -> Bool {
    guard case AI.AIError.service(let failure) = error else { return false }
    return failure.kind == EndpointContext.overflowKind
  }
}
