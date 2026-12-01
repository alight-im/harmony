import AI
import HarmonyCore
import KwiftDB

/// Writes one reply's events into the database.
///
/// Text and thinking deltas are gathered until the run calls `flush()`, which
/// it does every flush interval, so a fast model does not make one database
/// change per token and a stalled one still shows what it has said. Tool
/// calls are written at once, since the UI shows them as they start and
/// finish. The reply's blocks (docs/DATA.md, Message blocks) are kept in the
/// order the model produced them and written with the parts whenever a block
/// opens, so the app can show the reply in order while it streams. One
/// reply's run owns its writer, so it is a value.
struct ReplyStreamWriter: Sendable {
  private let start: ReplyStart
  private let server: SyncServer
  private let now: @Sendable () -> Int64
  private var pendingText = ""
  private var pendingThinking = ""
  private var textSequence: Int64 = 0
  private var thinkingSequence: Int64 = 0
  private var parts: [MessagePart] = []
  /// The reply's text, reasoning and call blocks so far, in order.
  private var blocks: [MessageBlock] = []
  /// Whether a block opened since the blocks were last written.
  private var blockOpened = false
  /// Live output of running tools, gathered until the next flush.
  private var pendingToolOutput: [String: String] = [:]
  /// The latest usage the provider reported for each model round. A round's
  /// usage events each repeat what the earlier ones said, so they replace
  /// one another rather than add up.
  private var roundUsage: [Int: AI.Usage] = [:]
  /// Added to each event's round, so a run continuing the reply after a
  /// handoff numbers its rounds after the earlier run's.
  private var roundBase = 0

  init(start: ReplyStart, server: SyncServer, now: @escaping @Sendable () -> Int64) {
    self.start = start
    self.server = server
    self.now = now
  }

  /// The tokens every round of the reply used.
  var usage: MessageUsage {
    var total = MessageUsage(input: 0, output: 0)
    for value in roundUsage.values {
      total.input += value.inputTokens ?? 0
      total.output += value.outputTokens ?? 0
      total.cachedInput += value.cacheReadTokens ?? 0
      total.reasoning += value.reasoningTokens ?? 0
    }
    return total
  }

  /// Each model round's usage as the provider reported it, for pricing.
  var rounds: [AI.Usage] { Array(roundUsage.values) }

  /// Starts numbering rounds after the ones recorded so far: the reply goes
  /// on in another harness run, which counts its rounds from 1 again
  /// (docs/DATA.md, Chats that switch to Work).
  mutating func continueAfterHandoff() {
    roundBase = roundUsage.keys.max() ?? roundBase
  }

  /// Records one harness event.
  mutating func record(_ event: AgentEvent) async throws {
    switch event {
    case .textDelta(_, let text):
      pendingText += text
      add(text, as: .text)
    case .reasoningDelta(_, let text):
      pendingThinking += text
      add(text, as: .reasoning)
    case .toolStarted(_, let call):
      try await flush()
      parts.append(MessagePart(
        call: call.id, tool: call.name, input: ToolCallText.text(call.arguments), fields: call.fields,
        purpose: call.purpose, state: .running))
      blocks.append(MessageBlock(kind: .call, call: call.id))
      try await writeParts()
    case .toolOutput(_, let id, let text):
      pendingToolOutput[id, default: ""] += text
    case .toolFinished(_, let id, let output):
      try await settle(id) { $0.output = ToolCallText.text(output); $0.state = .completed }
    case .toolFailed(_, let id, let message):
      try await settle(id) { $0.error = message; $0.state = .failed }
    case .usage(let round, let value):
      roundUsage[roundBase + round] = value
    case .contextUsed(let tokens, let contextLimit, let compactionTarget):
      try await server.call(.conversationContext, ConversationContextUse(
        owner: start.command.owner, conversation: start.command.conversation,
        tokens: Int64(tokens), contextLimit: Int64(contextLimit), compactionTarget: Int64(compactionTarget)))
    case .eventsTaken(_, let events):
      // Shown in the reply where the model read them (docs/DATA.md,
      // Conversation events).
      try await flush()
      for event in events {
        parts.append(MessagePart(event: event))
        blocks.append(MessageBlock(kind: .call, call: event.event))
      }
      try await writeParts()
    case .started, .generationStarted, .retrying, .contextCompacted, .completed:
      break
    }
  }

  /// Writes whatever text, thinking and live tool output are still gathered.
  mutating func flush() async throws {
    if !pendingToolOutput.isEmpty {
      var changed = false
      for (id, text) in pendingToolOutput {
        guard let index = parts.firstIndex(where: { $0.call == id }) else { continue }
        parts[index].output = (parts[index].output ?? "") + text
        changed = true
      }
      pendingToolOutput.removeAll()
      if changed { try await writeParts() }
    }
    if !pendingText.isEmpty {
      let text = pendingText
      pendingText = ""
      try await ReplySteps.append(text, to: start.textStream, sequence: textSequence, on: server)
      textSequence += 1
    }
    if !pendingThinking.isEmpty {
      let thinking = pendingThinking
      pendingThinking = ""
      try await ReplySteps.append(thinking, to: start.thinkingStream, sequence: thinkingSequence, on: server)
      thinkingSequence += 1
    }
    // After the streams, so the blocks never hold more than they do.
    if blockOpened { try await writeParts() }
  }

  /// Adds a delta to the last block when it is of the same kind, else opens
  /// a block for it.
  private mutating func add(_ text: String, as kind: MessageBlockKind) {
    if let last = blocks.indices.last, blocks[last].kind == kind {
      blocks[last].text = (blocks[last].text ?? "") + text
    } else {
      blocks.append(MessageBlock(kind: kind, text: text))
      blockOpened = true
    }
  }

  /// Writes the parts and the blocks.
  private mutating func writeParts() async throws {
    blockOpened = false
    try await ReplySteps.parts(parts, blocks: blocks, of: start, at: now(), on: server)
  }

  private mutating func settle(_ id: String, _ change: (inout MessagePart) -> Void) async throws {
    guard let index = parts.firstIndex(where: { $0.call == id }) else { return }
    try await flush()
    change(&parts[index])
    try await writeParts()
  }
}
