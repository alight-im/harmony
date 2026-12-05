import AI
import Foundation
import Kten
import Logging
import ModelBoard

/// The shared Swift 6 orchestration layer used by the server and iOS app.
///
/// `AgentHarness` coordinates AI SDK streaming, typed tool execution, durable
/// session snapshots, retries, and optional summary-based context compaction.
/// Prompts are loaded from the Markdown resource passed to its initializer.
public actor AgentHarness {
  private let gateway: AI.Gateway
  private let toolRegistry: AgentToolRegistry
  private let sessionStore: any AgentSessionStore
  let promptLibrary: AgentPromptLibrary
  private let retryPolicy: AgentRetryPolicy
  /// Told about every model request, for usage analytics (docs/USAGE.md).
  private let usageRecorder: (any ModelUsageRecording)?
  let aiBoundary = AgentAIBoundary()
  let logger = Logger(label: "harmony.agent")
  private var activeSessions = Set<String>()

  /// Creates a harness with explicit model routing, typed tools, prompts, and storage.
  public init(
    gateway: AI.Gateway,
    tools: AgentToolRegistry,
    sessionStore: any AgentSessionStore,
    promptLibrary: AgentPromptLibrary,
    retryPolicy: AgentRetryPolicy = AgentRetryPolicy(),
    usage: (any ModelUsageRecording)? = nil
  ) {
    self.gateway = gateway
    self.toolRegistry = tools
    self.sessionStore = sessionStore
    self.promptLibrary = promptLibrary
    self.retryPolicy = retryPolicy
    self.usageRecorder = usage
  }

  /// The prompt library's section `section`, rendered without values, such
  /// as a note a caller sends as a user turn.
  ///
  /// - Throws: When the section does not exist or still needs values.
  public nonisolated func prompt(section: String, values: [String: String] = [:]) throws -> String {
    try promptLibrary.render(section: section, values: values)
  }

  /// Starts a user turn and returns its lifecycle as an asynchronous event stream.
  ///
  /// The turn starts from the transcript saved as `base`, or from the one
  /// saved as `sessionID` when `base` is nil, or from nothing. It is saved as
  /// `sessionID`, so branching conversations keep one transcript per reply:
  /// an edit or a retry continues from the earlier reply it follows, and
  /// leaves that reply's transcript untouched.
  ///
  /// Cancelling the task that consumes the returned stream cancels provider
  /// activity. A second active turn using the same session identifier fails
  /// before modifying the saved conversation.
  ///
  /// `events` are a turn's events in place of or before the person's text:
  /// a reply that answers a `system` message is started by them
  /// (docs/DATA.md, Conversation events). Events waiting in the
  /// conversation (``AgentProfile/steering``) join the turn too.
  public nonisolated func run(
    sessionID: String,
    continuing base: String? = nil,
    userText: String,
    events: [ConversationEvent] = [],
    attachments: [AgentAttachment] = [],
    profile: AgentProfile
  ) -> AsyncThrowingStream<AgentEvent, any Error> {
    AsyncThrowingStream<AgentEvent, any Error>(AgentEvent.self, bufferingPolicy: .unbounded) {
      continuation in
      let task = Task {
        do {
          try await self.execute(
            sessionID: sessionID,
            base: base,
            userText: userText,
            events: events,
            attachments: attachments,
            profile: profile,
            continuation: continuation
          )
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { @Sendable _ in task.cancel() }
    }
  }

  private func execute(
    sessionID: String,
    base: String?,
    userText: String,
    events: [ConversationEvent],
    attachments: [AgentAttachment],
    profile: AgentProfile,
    continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws {
    guard !sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw AgentHarnessError.corruptSession(sessionID)
    }
    guard activeSessions.insert(sessionID).inserted else {
      throw AgentHarnessError.activeRun(sessionID)
    }
    defer { activeSessions.remove(sessionID) }

    continuation.yield(.started(runID: UUID().uuidString.lowercased(), sessionID: sessionID))
    var conversation = try await sessionStore.load(sessionID: base ?? sessionID)
      ?? AgentConversation(sessionID: sessionID)
    conversation.sessionID = sessionID
    // A reply stopped while its tools ran left their calls unanswered, and
    // every provider refuses a call without its result.
    conversation.messages = try Self.answeringStoppedCalls(conversation.messages, boundary: aiBoundary)
    var turn: [AI.Input] = []
    var seen = conversation.memorySeen
    if let update = profile.instructionsUpdate {
      let note = try promptLibrary.render(section: AgentPromptLibrary.instructionsUpdateSection, values: ["instructions": update])
      // A transcript that holds the update already keeps it where it was.
      let noted = conversation.messages.contains { message in
        guard case .user(let parts) = message else { return false }
        return parts.contains { if case .text(let part) = $0 { part.text == note } else { false } }
      }
      if !noted {
        turn.append(.text(AI.TextPart(note)))
        // The update replaces the instructions, memory included, with
        // those the prefix holds: what earlier notes told no longer stands.
        seen = nil
      }
    }
    if let changes = profile.memoryChanges {
      let pending = changes.pending(after: seen)
      if pending.isEmpty {
        conversation.memorySeen = changes.seen(after: seen)
      } else {
        let update = try changes.note(pending, prompts: promptLibrary)
        let whole = try promptLibrary.render(
          section: changes.work ? AgentPromptLibrary.workMemoryReplaceSection : AgentPromptLibrary.memoryReplaceSection,
          values: (profile.memory ?? AgentMemory(profile: "", pages: "", work: changes.work)).promptValues)
        // The whole memory goes instead only when it is the shorter note.
        if whole.count < update.count {
          turn.append(.text(AI.TextPart(whole)))
          conversation.memorySeen = AgentMemorySeen(from: 0, to: changes.end)
        } else {
          turn.append(.text(AI.TextPart(update)))
          conversation.memorySeen = changes.seen(after: seen)
        }
      }
    }
    turn += try workUpdates(profile.work, missingFrom: conversation.messages).map { .text(AI.TextPart($0)) }
    // Events that waited for this turn come before the person's text.
    let waiting = try await profile.steering?() ?? []
    let shown = waiting.filter { $0.displayed != true }
    if !shown.isEmpty { continuation.yield(.eventsTaken(round: 0, events: shown)) }
    let eventText = try render(events + waiting)
    if let eventText { turn.append(.text(AI.TextPart(eventText))) }
    if !userText.isEmpty || (attachments.isEmpty && eventText == nil) { turn.append(.text(AI.TextPart(userText))) }
    for attachment in attachments { turn.append(try attachment.input(prompts: promptLibrary)) }
    conversation.messages.append(.user(turn))
    // Another model's count says nothing of what this one will hold.
    if profile.contextPolicy.fitsWindow, conversation.lastModel != profile.model.identity {
      conversation.contextTokens = nil
    }
    conversation.lastModel = profile.model.identity
    conversation.updatedAt = .now
    try await sessionStore.save(conversation)
    let recentTranscript = try renderTranscript(
      Array(conversation.messages.suffix(min(2, conversation.messages.count))), aiBoundary: aiBoundary)
    var estimatedContextTokens: Int?
    if let tokens = conversation.contextTokens {
      estimatedContextTokens = tokens + Self.estimatedTokens(in: recentTranscript)
    } else {
      estimatedContextTokens = Self.estimatedTokens(
        in: try renderTranscript(conversation.messages, aiBoundary: aiBoundary))
    }

    var tools = try toolRegistry.adding(profile.tools, promptLibrary: promptLibrary)
    if let names = profile.toolNames { tools = tools.restricted(to: names) }
    var shared = try profile.instructions ?? instructions(
      section: profile.promptSection, memory: profile.memory, following: profile.conversationInstructions)
    if profile.bashMode {
      shared += "\n\n" + (try promptLibrary.render(section: AgentPromptLibrary.bashSection, values: [:]))
    }
    // The Work functions' names belong with the cached instructions: they
    // change only with Harmony itself (PLUGIN_ARCHITECTURE.md, Tool discovery).
    if let work = profile.work {
      shared += "\n\n" + (try promptLibrary.render(section: AgentPromptLibrary.workSection, values: [
        "tools": work.names.map { "- `\($0)`" }.joined(separator: "\n"),
        "plugins": work.plugins.map { "- \($0)" }.joined(separator: "\n"),
        "editing": try promptLibrary.render(
          section: work.editsWithV4A ? AgentPromptLibrary.workEditingV4ASection : AgentPromptLibrary.workEditingSection,
          values: [:]),
      ]))
      if !work.base.isEmpty {
        shared += "\n\n" + (try promptLibrary.render(section: AgentPromptLibrary.loadedToolsSection, values: [
          "tools": work.base.joined(separator: "\n\n"), "skills": work.baseSkills.joined(separator: "\n\n"),
        ]))
      }
    }
    if profile.isSubagent {
      shared += "\n\n" + (try promptLibrary.render(section: AgentPromptLibrary.subagentSection, values: [:]))
      if let path = profile.ownMountPath {
        shared += "\n\n" + (try promptLibrary.render(
          section: AgentPromptLibrary.subagentMountSection, values: ["path": path]))
      }
    }
    if let folder = profile.folderInstructions, !folder.isEmpty {
      shared += "\n\n" + (try promptLibrary.folderInstructions(folder, aiBoundary: aiBoundary))
    }
    if let closing = profile.closing { shared += "\n\n" + closing }
    var usage: [AI.Usage] = []
    var round = 1
    // Tool calls since the model last wrote to the person (Commentary).
    var callsSinceCommentary = 0
    // What the model wrote before its length limit stopped it, and how often
    // in a row that happened.
    var cutText = ""
    var cutOffs = 0
    // Which model answers: 0 is the profile's own, n the nth fallback; once a
    // reply moves on, later rounds stay there.
    var modelIndex = 0
    let offered = try aiBoundary.toolDefinitions(
      tools.definitions,
      purpose: try promptLibrary.render(section: AgentPromptLibrary.toolCallDescriptionSection, values: [:]))
    // For a window each request is fitted to: what every request holds
    // beside its messages, whether the model has just said it is full, and
    // whether the history must compact for that now.
    let overhead = profile.contextPolicy.fitsWindow
      ? try requestOverhead(instructions: shared, project: profile.projectDescription, tools: offered) : 0
    var foundFull = false
    var mustCompact = false
    while true {
      if let maximumToolRounds = profile.maximumToolRounds, round > maximumToolRounds {
        throw AgentHarnessError.toolRoundLimit(maximumToolRounds)
      }
      try Task.checkCancellation()
      let messagesBefore = conversation.messages.count
      let compacted = try await compactIfNeeded(
        &conversation,
        profile: profile,
        round: round,
        estimatedContextTokens: &estimatedContextTokens,
        overhead: overhead,
        force: mustCompact,
        continuation: continuation
      )
      // Nothing left to take away: asking again would fill it again.
      if mustCompact, !compacted { throw AgentHarnessError.contextFull }
      mustCompact = false
      // Only compaction takes messages away, and with them what they told.
      if conversation.messages.count < messagesBefore {
        conversation.messages += try workUpdates(profile.work, missingFrom: conversation.messages).map { .user(text: $0) }
      }
      conversation.updatedAt = .now
      try await sessionStore.save(conversation)

      let project = try profile.projectDescription.map {
        try promptLibrary.render(section: AgentPromptLibrary.projectSection, values: ["description": $0])
      }
      let systemPrompt = shared + "\n\n" + (try promptLibrary.render(
        section: AgentPromptLibrary.conversationSection,
        values: [
          "conversation_summary": conversation.summary.isEmpty || profile.smallContext != nil ? "" : try promptLibrary.render(
            section: AgentPromptLibrary.compactedSummarySection, values: ["summary": conversation.summary]),
          "project": project ?? "",
        ]
      ))
      var caching = PromptCaching.standard
      caching.key = profile.cacheKey
      let requestMessageCount = conversation.messages.count
      let request = AI.Request(
        model: modelIndex == 0 ? profile.model : profile.fallbackModels[modelIndex - 1],
        messages: try profile.smallContext.map {
          try Self.fitting(conversation.messages, instructions: systemPrompt, tokens: $0)
        } ?? conversation.messages,
        instructions: systemPrompt,
        tools: offered,
        reasoningEffort: modelIndex == 0 ? profile.reasoningEffort : nil,
        caching: caching
      )
      if let observer = profile.requestObserver { await observer(request, round) }
      let sentTokens = profile.contextPolicy.fitsWindow ? try heldTokens(conversation, overhead: overhead) : 0
      // What this request has shown the person, should it fail part way.
      var shown = ""
      let response: AI.Response
      do {
        response = try await streamWithFailover(
          request, profile: profile, modelIndex: &modelIndex, round: round, shown: &shown, continuation: continuation)
      } catch {
        // The model holds less than was sent: the history compacts once and
        // the reply goes on. A second refusal in a row is its failure.
        guard profile.contextPolicy.fitsWindow, !foundFull, Self.isOverflow(error) else { throw error }
        foundFull = true
        logger.warning(
          "a request was more than the model holds; compacting and going on",
          metadata: ["session": "\(sessionID)", "round": "\(round)", "error": "\(error)"])
        // Words already shown stay, and the model goes on from them instead
        // of writing them again.
        if !shown.isEmpty {
          cutText += shown
          conversation.messages.append(.assistant([.text(AI.TextPart(shown))]))
          conversation.messages.append(
            .user(text: try promptLibrary.render(section: AgentPromptLibrary.cutOffContinueSection, values: [:])))
        }
        let made = try await compactIfNeeded(
          &conversation, profile: profile, round: round, estimatedContextTokens: &estimatedContextTokens,
          overhead: overhead, force: true, continuation: continuation)
        guard made else { throw error }
        conversation.contextTokens = nil
        round += 1
        continue
      }
      // streamWithFailover can switch providers inside a round. Report
      // the endpoint that answered, including on a handoff to Work.
      let fallbackIndex = modelIndex == 0 ? nil : modelIndex - 1
      let answered = fallbackIndex.map { profile.fallbackModels[$0] } ?? profile.model
      // Its safeguards stopped it: what it wrote is incomplete, and a tool
      // it asked for must not run.
      if let stop = Self.safeguardStop(in: response, model: answered.displayName) {
        throw AgentHarnessError.stoppedBySafeguards(stop)
      }
      usage.append(response.usage)
      // A request that fit: the next time the window is full is a new one.
      if response.finishReason != .length { foundFull = false }
      conversation.lastModel = answered.identity
      conversation.contextTokens = AgentContextPolicy.contextTokens(
        response.usage, provider: answered.identity.provider)
      // Some servers report zero: no count at all, or a fitted window would
      // never look full.
      if profile.contextPolicy.fitsWindow, conversation.contextTokens == 0 { conversation.contextTokens = nil }
      if let tokens = conversation.contextTokens {
        continuation.yield(.contextUsed(
          tokens: tokens,
          contextLimit: profile.contextPolicy.contextLimitTokens,
          compactionTarget: profile.contextPolicy.compactAtTokens))
      }
      conversation.messages.append(.assistant(response.output))
      conversation.updatedAt = .now
      try await sessionStore.save(conversation)

      let calls = response.output.compactMap { output -> AI.ToolCall? in
        guard case .call(let call) = output else { return nil }
        return call
      }
      if !calls.isEmpty {
        cutOffs = 0
        cutText = ""
      }
      guard !calls.isEmpty else {
        // Stopped by the length limit, not finished: it goes on from there.
        if response.finishReason == .length {
          // Cut off by a full window rather than by an answer's own limit:
          // there is room to go on only after compacting.
          if profile.contextPolicy.fitsWindow,
            (conversation.contextTokens ?? sentTokens)
              + (response.usage.outputTokens ?? Self.smallContextEstimate(Self.text(of: response)))
              >= profile.contextPolicy.compactAtTokens
          {
            guard !foundFull else { throw AgentHarnessError.contextFull }
            foundFull = true
            mustCompact = true
          }
          cutOffs += 1
          guard cutOffs <= Self.longestCutOffRun else { throw AgentHarnessError.answerTooLong }
          if Self.writesText(response) {
            cutText += Self.text(of: response)
          } else {
            // Thinking alone, unfinished: a provider takes no empty answer back.
            conversation.messages.removeLast()
          }
          conversation.messages.append(
            .user(text: try promptLibrary.render(section: AgentPromptLibrary.cutOffContinueSection, values: [:])))
          estimatedContextTokens = try estimateContextAfterAppend(
            conversation, from: requestMessageCount, base: conversation.contextTokens)
          logger.warning(
            "an answer reached its length limit; asking the model to go on",
            metadata: ["session": "\(sessionID)", "model": "\(answered.identity)", "round": "\(round)"])
          round += 1
          continue
        }
        // Messages that arrived while it answered start one more step
        // instead of being left for no one (docs/DATA.md, Steering).
        if try await takeSteering(into: &conversation, profile: profile, round: round, continuation: continuation) {
          estimatedContextTokens = try estimateContextAfterAppend(
            conversation, from: requestMessageCount, base: conversation.contextTokens)
          round += 1
          continue
        }
        let answer = cutText + Self.text(of: response)
        continuation.yield(
          .completed(
            AgentRunResult(
              sessionID: sessionID,
              text: answer,
              model: answered.identity,
              rounds: round,
              usage: usage,
              fallbackIndex: fallbackIndex
            )
          )
        )
        return
      }

      if let maximumToolRounds = profile.maximumToolRounds, round >= maximumToolRounds {
        throw AgentHarnessError.toolRoundLimit(maximumToolRounds)
      }
      // Commentary: the person should see what the model is doing. A
      // response with text to the person starts the count again; after
      // `commentaryInterval` calls without any, the calls still run and a
      // short reminder follows their results. A call is never refused for
      // it: a refusal invites a text-only reply, which ends the turn.
      let wroteToPerson = response.output.contains { output in
        if case .text(let part) = output { !part.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } else { false }
      }
      if wroteToPerson { callsSinceCommentary = 0 }

      // A message that goes in at once makes the tool the reply waits on
      // step aside (docs/DATA.md, Steering).
      let interruption = AgentToolInterruption()
      var results = try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { await self.watch(profile, raising: interruption) }
        defer { group.cancelAll() }
        return try await AgentToolInterruption.$current.withValue(interruption) {
          try await execute(calls, tools: tools, round: round, continuation: continuation)
        }
      }
      callsSinceCommentary += calls.count
      if profile.contextPolicy.fitsWindow {
        results = try fitted(results, in: conversation, policy: profile.contextPolicy, overhead: overhead)
      }
      conversation.messages.append(.toolResults(results))
      if callsSinceCommentary >= Self.commentaryInterval {
        conversation.messages.append(.user(text: Self.commentaryReminder))
        callsSinceCommentary = 0
      }
      conversation.updatedAt = .now
      try await sessionStore.save(conversation)
      // A tool asked for the rest of the turn to run with another profile
      // (docs/DATA.md, Chats that switch to Work): the caller continues this
      // saved transcript.
      if let handoff = profile.handoff, await handoff() {
        continuation.yield(
          .completed(
            AgentRunResult(
              sessionID: sessionID, text: "", model: answered.identity, rounds: round, usage: usage,
              handedOff: true, fallbackIndex: fallbackIndex)))
        return
      }
      // The next step reads what was sent while the tools ran.
      _ = try await takeSteering(into: &conversation, profile: profile, round: round, continuation: continuation)
      estimatedContextTokens = try estimateContextAfterAppend(
        conversation, from: requestMessageCount, base: conversation.contextTokens)
      round += 1
    }
  }

  /// What the person and the model read about a call whose arguments were cut off.
  static let incompleteCall =
    "This step was cut off before it was complete, so nothing ran. Make the whole call again, or split it into smaller ones."

  /// How many answers in a row may reach the length limit before the reply fails.
  static let longestCutOffRun = 3

  /// The response's own words.
  private static func text(of response: AI.Response) -> String {
    response.output.compactMap { output -> String? in
      guard case .text(let part) = output else { return nil }
      return part.text
    }.joined()
  }

  /// A refusal object marks a provider stop even when it has no details.
  /// Other providers can give the person a complete refusal as an answer.
  static func safeguardStop(in response: AI.Response, model: String) -> SafeguardStop? {
    guard response.finishReason == .refusal else { return nil }
    // Models outside the catalog can have no display name. Use the id
    // the provider actually served before falling back to the request.
    let identity = response.model.identity
    let names = [model, response.servedModel, response.model.remoteIDs.first?.id]
    let name = names.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .first { !$0.isEmpty } ?? "\(identity.family.displayName) \(identity.version)".trimmingCharacters(in: .whitespaces)
    guard case .object(let details) = response.providerMetadata?["refusal"] else {
      return writesText(response) ? nil : SafeguardStop(model: name)
    }
    return SafeguardStop(
      model: name, category: details["category"]?.stringValue, explanation: details["explanation"]?.stringValue)
  }

  /// Whether a response has words for the person.
  private static func writesText(_ response: AI.Response) -> Bool {
    response.output.contains { output in
      if case .text(let part) = output { !part.text.allSatisfy(\.isWhitespace) } else { false }
    }
  }

  /// Adds the conversation's waiting events to the history as one user
  /// message, tells the caller to show them, and answers whether there were
  /// any (docs/DATA.md, Conversation events).
  private func takeSteering(
    into conversation: inout AgentConversation, profile: AgentProfile, round: Int,
    continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws -> Bool {
    guard let steering = profile.steering else { return false }
    let events = try await steering()
    guard let text = try render(events) else { return false }
    conversation.messages.append(.user(text: text))
    conversation.updatedAt = .now
    try await sessionStore.save(conversation)
    let shown = events.filter { $0.displayed != true }
    if !shown.isEmpty { continuation.yield(.eventsTaken(round: round, events: shown)) }
    return true
  }

  /// `events` as the model reads them, oldest first: a message as its text,
  /// any other event through the `agent.event` section, which says it is
  /// not the person's turn. Nil when there are none.
  private func render(_ events: [ConversationEvent]) throws -> String? {
    guard !events.isEmpty else { return nil }
    return try events.map { event in
      guard event.kind != .message else { return event.text }
      return try promptLibrary.render(
        section: AgentPromptLibrary.eventSection, values: ["kind": event.kind.rawValue, "text": event.text])
    }.joined(separator: "\n\n")
  }

  /// How often the harness asks ``AgentProfile/interruption`` while tools run.
  public static let interruptionInterval = Duration.milliseconds(400)

  /// Raises `interruption` once `profile`'s ``AgentProfile/interruption``
  /// answers true; runs until cancelled. A failed check is logged and the
  /// next one tried: the tools then simply finish as usual.
  private nonisolated func watch(
    _ profile: AgentProfile, raising interruption: AgentToolInterruption
  ) async {
    guard let check = profile.interruption else { return }
    while !Task.isCancelled {
      do {
        if try await check() {
          await interruption.raise()
          return
        }
        try await Task.sleep(for: Self.interruptionInterval)
      } catch is CancellationError {
        logger.debug("interruption watcher cancelled")
        return
      } catch {
        logger.warning("checking for an interrupting message failed", metadata: ["error": "\(error)"])
        do {
          try await Task.sleep(for: Self.interruptionInterval)
        } catch is CancellationError {
          logger.debug("interruption watcher cancelled during retry")
          return
        } catch {
          logger.warning("waiting to retry interruption check failed", metadata: ["error": "\(error)"])
          return
        }
      }
    }
  }

  /// Starts the kept history when a compaction cut inside one turn: the
  /// person's request and the work before it are in the summary.
  static let continuingNote =
    "(The conversation so far, my request included, is summarized in your instructions. Continue the work from there.)"

  /// How many tool calls a reply makes between two messages to the person
  /// before ``commentaryReminder`` follows the results (Commentary).
  static let commentaryInterval = 5

  /// A calm reminder, never a refusal: the work goes on, and the update
  /// travels in the same reply as the next call.
  static let commentaryReminder =
    "(Reminder: the person has not heard from you for a few steps. In your next reply, put one or two short "
    + "sentences on what you found and what you do next, together with your next tool call, and keep working.)"

  /// What a call left unanswered by a stopped reply answers.
  static let stoppedCallResult = "Stopped: the person stopped the reply before this call answered."

  /// `messages` with a result for every tool call no result follows: each
  /// assistant message with calls is followed by the results of all of
  /// them, the missing ones answered ``stoppedCallResult``.
  static func answeringStoppedCalls(_ messages: [AI.Message], boundary: AgentAIBoundary) throws -> [AI.Message] {
    var repaired: [AI.Message] = []
    for (index, message) in messages.enumerated() {
      repaired.append(message)
      guard case .assistant(let output) = message else { continue }
      let calls = output.compactMap { part -> AI.ToolCall? in
        if case .call(let call) = part { call } else { nil }
      }
      guard !calls.isEmpty else { continue }
      let next = index + 1 < messages.count ? messages[index + 1] : nil
      var answered: Set<String> = []
      if case .toolResults(let results)? = next { answered = Set(results.map(\.id)) }
      let missing = try calls.filter { !answered.contains($0.id) }.map {
        AI.ToolResult(id: $0.id, output: try boundary.sdkValue(.string(Self.stoppedCallResult)))
      }
      guard !missing.isEmpty else { continue }
      if case .toolResults? = next {
        // Completed below: the next message's results gain the missing ones.
        continue
      }
      repaired.append(.toolResults(missing))
    }
    // A results message missing some calls' results gets them.
    for index in repaired.indices.dropFirst() {
      guard case .toolResults(let results) = repaired[index],
        case .assistant(let output) = repaired[index - 1]
      else { continue }
      let answered = Set(results.map(\.id))
      let missing = try output.compactMap { part -> AI.ToolResult? in
        guard case .call(let call) = part, !answered.contains(call.id) else { return nil }
        return AI.ToolResult(id: call.id, output: try boundary.sdkValue(.string(Self.stoppedCallResult)))
      }
      if !missing.isEmpty { repaired[index] = .toolResults(results + missing) }
    }
    return repaired
  }

  /// The agent section `section` rendered with `memory`, then how the person
  /// wants to be talked to: the part of the instructions every conversation
  /// with a model shares.
  public nonisolated func instructions(
    section: String, memory: AgentMemory?, following wishes: ConversationInstructions? = nil
  ) throws -> String {
    let rendered = try memory.map { memory in
      try promptLibrary.render(
        section: memory.work ? AgentPromptLibrary.workMemorySection : AgentPromptLibrary.memorySection,
        values: memory.promptValues)
    }
    let agent = try promptLibrary.render(section: section, values: ["memory": rendered ?? ""])
    guard let wishes, !wishes.isEmpty else { return agent }
    return agent + "\n\n" + (try promptLibrary.render(
      section: AgentPromptLibrary.conversationInstructionsSection, values: wishes.promptValues))
  }

  /// The names of the tools a run with `tools` added is offered, sorted.
  public nonisolated func toolNames(adding tools: [any AnyAgentTool]) throws -> [String] {
    try toolRegistry.adding(tools, promptLibrary: promptLibrary).names
  }

  /// Asks `model` one question outside any conversation, for background
  /// work such as the memory librarian: nothing is saved and no events are
  /// reported. Tools run as in a reply, each described by its `tool.<name>`
  /// section, until the model answers in text.
  ///
  /// - Parameters:
  ///   - required: A tool the model must call. The call runs and the answer
  ///     ends there, with whatever text came with it.
  /// - Returns: The model's final text.
  /// - Throws: What the gateway or a tool throws, or
  ///   `AgentHarnessError.toolRoundLimit` after `maximumRounds` responses.
  public func ask(
    model: ModelBoard.Model,
    instructions: String,
    prompt: String,
    tools: [any AnyAgentTool] = [],
    requiring required: String? = nil,
    maximumRounds: Int = 8
  ) async throws -> String {
    let registry = try AgentToolRegistry(tools: tools, promptLibrary: promptLibrary)
    let (_, ignored) = AsyncThrowingStream.makeStream(of: AgentEvent.self, throwing: (any Error).self)
    defer { ignored.finish() }
    var messages: [AI.Message] = [.user(text: prompt)]
    for round in 1...max(1, maximumRounds) {
      let request = AI.Request(
        model: model,
        messages: messages,
        instructions: instructions,
        tools: try aiBoundary.toolDefinitions(registry.definitions),
        toolChoice: required.map { .tool(named: $0) }
      )
      var shown = ""
      let response = try await streamResponse(request, round: round, shown: &shown, continuation: ignored)
      messages.append(.assistant(response.output))
      let text = response.output.compactMap { output -> String? in
        guard case .text(let part) = output else { return nil }
        return part.text
      }.joined()
      let calls = response.output.compactMap { output -> AI.ToolCall? in
        guard case .call(let call) = output else { return nil }
        return call
      }
      guard !calls.isEmpty else { return text }
      let results = try await execute(calls, tools: registry, round: round, continuation: ignored)
      if required != nil { return text }
      messages.append(.toolResults(results))
    }
    throw AgentHarnessError.toolRoundLimit(maximumRounds)
  }

  private func execute(
    _ calls: [AI.ToolCall],
    tools: AgentToolRegistry,
    round: Int,
    continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws -> [AI.ToolResult] {
    var results: [AI.ToolResult] = []
    for sdkCall in calls {
      try Task.checkCancellation()
      guard let definition = tools.tool(named: sdkCall.name) else {
        let call = AgentToolCall(
          id: sdkCall.id, name: sdkCall.name, arguments: .string(aiBoundary.display(sdkCall.input)))
        continuation.yield(.toolStarted(round: round, call: call))
        let message = AgentHarnessError.unknownTool(sdkCall.name).localizedDescription
        continuation.yield(.toolFailed(round: round, callID: call.id, message: message))
        results.append(AI.ToolResult(id: call.id, output: try aiBoundary.sdkValue(.string(message))))
        continue
      }
      // Argument text the model's output cut off: answered like any bad
      // argument, so the model calls again instead of the reply failing.
      if let inputError = sdkCall.inputError {
        let call = AgentToolCall(id: sdkCall.id, name: sdkCall.name, arguments: .string(""))
        continuation.yield(.toolStarted(round: round, call: call))
        logger.warning(
          "a tool call arrived incomplete",
          metadata: ["tool": "\(sdkCall.name)", "round": "\(round)", "error": "\(inputError)"])
        continuation.yield(.toolFailed(round: round, callID: call.id, message: Self.incompleteCall))
        results.append(AI.ToolResult(id: call.id, output: try aiBoundary.sdkValue(.string(Self.incompleteCall))))
        continue
      }
      let tool = definition.tool
      let arguments: KtenValue
      do {
        arguments = try aiBoundary.typedArguments(sdkCall.input, tool: tool)
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        logger.warning("Rejected a tool argument", metadata: [
          "tool": "\(tool.name)", "round": "\(round)", "cause": "\(type(of: error))",
        ])
        // A rejected input has not been through the tool's hidden-field filter.
        let call = AgentToolCall(id: sdkCall.id, name: sdkCall.name, arguments: .string(""))
        continuation.yield(.toolStarted(round: round, call: call))
        let message = error.localizedDescription
        continuation.yield(.toolFailed(round: round, callID: call.id, message: message))
        results.append(AI.ToolResult(id: call.id, output: try aiBoundary.sdkValue(.string(message))))
        continue
      }
      let call = AgentToolCall(
        id: sdkCall.id, name: sdkCall.name, arguments: arguments,
        purpose: aiBoundary.purpose(of: arguments, tool: tool),
        fields: aiBoundary.fields(of: arguments, tool: tool))
      continuation.yield(.toolStarted(round: round, call: call))
      do {
        let shown = AgentToolShownLists()
        let output = try await AgentToolShownLists.$current.withValue(shown) {
          try await definition.tool.call(arguments: arguments, progress: { text in
            continuation.yield(.toolOutput(round: round, callID: call.id, text: text))
          })
        }
        let lists = await shown.lists
        if !lists.isEmpty { continuation.yield(.toolShown(round: round, callID: call.id, lists: lists)) }
        continuation.yield(.toolFinished(round: round, callID: call.id, output: output))
        results.append(AI.ToolResult(id: call.id, output: try aiBoundary.sdkValue(output)))
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        continuation.yield(.toolFailed(round: round, callID: call.id, message: message))
        results.append(
          AI.ToolResult(id: call.id, output: try aiBoundary.sdkValue(.string(message)))
        )
      }
    }
    return results
  }

  /// Streams `request`. When its model fails for good, or its retries run
  /// out, the same history goes to the next of `profile.fallbackModels` and
  /// the reply carries on instead of failing; `modelIndex` remembers where it
  /// moved to. The person is told through a `retrying` event.
  private func streamWithFailover(
    _ first: AI.Request, profile: AgentProfile, modelIndex: inout Int, round: Int, shown: inout String,
    continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws -> AI.Response {
    var request = first
    while true {
      do {
        return try await streamResponse(request, round: round, shown: &shown, continuation: continuation)
      } catch {
        if Task.isCancelled { throw CancellationError() }
        guard let aiError = error as? AI.AIError, retryPolicy.shouldFailOver(aiError),
          modelIndex < profile.fallbackModels.count
        else { throw error }
        let next = profile.fallbackModels[modelIndex]
        modelIndex += 1
        logger.warning(
          "model failed; continuing on the fallback model",
          metadata: ["error": "\(aiError)", "fallback": "\(next.displayName)"])
        continuation.yield(
          .retrying(
            round: round, nextAttempt: 1, delaySeconds: 0,
            message: "\(aiError.localizedDescription) Continuing on \(next.displayName)."))
        request = AI.Request(
          model: next, messages: request.messages, instructions: request.instructions, tools: request.tools,
          reasoningEffort: nil, caching: request.caching)
      }
    }
  }

  private func streamResponse(
    _ request: AI.Request,
    round: Int,
    shown: inout String,
    continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws -> AI.Response {
    for attempt in 1...retryPolicy.maximumAttempts {
      try Task.checkCancellation()
      continuation.yield(.generationStarted(round: round, attempt: attempt))
      let receipt = ModelCallReceipt()
      let started = Date()
      let sent = ContinuousClock.now
      var firstOutput: Duration?
      var reported: AI.Usage?
      do {
        var completed: AI.Response?
        // The gateway's producer task starts here and keeps the receipt,
        // which the login transport fills in.
        let events = ModelCallReceipt.$current.withValue(receipt) { gateway.stream(request) }
        for try await event in events {
          try Task.checkCancellation()
          switch event {
          case .textDelta(let part):
            if firstOutput == nil { firstOutput = .now - sent }
            shown += part.text
            continuation.yield(.textDelta(round: round, text: part.text))
          case .reasoningDelta(let reasoning):
            if firstOutput == nil { firstOutput = .now - sent }
            continuation.yield(.reasoningDelta(round: round, text: reasoning.text))
          case .usage(let value):
            reported = value
            continuation.yield(.usage(round: round, value: value))
          case .completed(let response):
            completed = response
          case .failed(let error):
            throw error
          case .textStart, .textEnd, .reasoningStart, .reasoningEnd,
            .toolCallStart, .toolCallDelta, .toolCallEnd:
            break
          }
        }
        guard let completed else { throw AgentHarnessError.missingCompletion }
        await report(
          request, usage: completed.usage, round: round, attempt: attempt, started: started, sent: sent,
          firstOutput: firstOutput, ending: .completed, receipt: receipt)
        return completed
      } catch {
        await report(
          request, usage: reported, round: round, attempt: attempt, started: started, sent: sent,
          firstOutput: firstOutput, ending: Self.ending(of: error), receipt: receipt)
        if Task.isCancelled { throw CancellationError() }
        guard
          let aiError = error as? AI.AIError,
          attempt < retryPolicy.maximumAttempts,
          retryPolicy.shouldRetry(aiError)
        else {
          throw error
        }
        let delay = retryPolicy.delaySeconds(after: attempt)
        continuation.yield(
          .retrying(
            round: round,
            nextAttempt: attempt + 1,
            delaySeconds: delay,
            message: aiError.localizedDescription
          )
        )
        if delay > 0 { try await Task.sleep(for: .seconds(Int64(delay))) }
      }
    }
    throw AgentHarnessError.missingCompletion
  }

  /// Compacts the history when it is large, or with `force` because the model
  /// said it is full. Answers whether it took anything away.
  private func compactIfNeeded(
    _ conversation: inout AgentConversation,
    profile: AgentProfile,
    round: Int,
    estimatedContextTokens: inout Int?,
    overhead: Int,
    force: Bool,
    continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws -> Bool {
    // A small context keeps only its newest turns in each request
    // (``fitting(_:instructions:tokens:)``): a summary would not fit either.
    guard profile.smallContext == nil else { return false }
    if profile.contextPolicy.fitsWindow {
      return try await compactToFit(
        &conversation, profile: profile, round: round, overhead: overhead, force: force, continuation: continuation)
    }
    let policy = profile.contextPolicy
    let isLarge = (conversation.contextTokens ?? 0) >= policy.compactAtTokens
      || (estimatedContextTokens ?? 0) >= policy.compactAtTokens
    guard isLarge || conversation.messages.count > policy.maximumMessages else { return false }

    // The kept part starts at a user message when one is recent enough;
    // within one long turn (a Work run's many tool rounds) it starts at an
    // assistant message instead, after a note standing for the turn's start.
    let desired = max(1, conversation.messages.count - policy.recentMessagesToKeep)
    let messages = conversation.messages
    let atUser = messages.indices.dropFirst(desired).first { Self.isUserMessage(messages[$0]) }
    let atAssistant = messages.indices.dropFirst(desired).first {
      if case .assistant = messages[$0] { true } else { false }
    }
    guard let splitIndex = atUser ?? atAssistant, splitIndex > 0 else { return false }
    try await summarize(
      &conversation, upTo: splitIndex, continuing: atUser == nil, profile: profile, round: round,
      continuation: continuation)
    estimatedContextTokens = nil
    return true
  }

  /// Puts the messages before `splitIndex` into the conversation's summary.
  /// With `continuing`, the cut is inside one turn and a note stands for its
  /// start.
  func summarize(
    _ conversation: inout AgentConversation, upTo splitIndex: Int, continuing: Bool, profile: AgentProfile,
    round: Int, continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws {
    let policy = profile.contextPolicy
    let oldTranscript = try renderTranscript(
      Array(conversation.messages[..<splitIndex]), aiBoundary: aiBoundary)
    let boundedTranscript = String(oldTranscript.suffix(policy.maximumTranscriptCharacters))
    let prompt = try promptLibrary.render(
      section: AgentPromptLibrary.contextSummarySection,
      values: [
        "existing_memory": conversation.summary,
        "conversation_transcript": boundedTranscript,
      ]
    )
    var summary: String?
    var summaryFailure: (model: ModelBoard.Model, error: any Error)?
    // The background model, then the fallback model, then the reply's own,
    // each once.
    var candidates: [ModelBoard.Model] = []
    for model in policy.summaryModels + [profile.model] where !candidates.contains(where: { $0.identity == model.identity }) {
      candidates.append(model)
    }
    for candidate in candidates {
      do {
        summary = try await generateSummary(
          prompt, with: candidate, round: round, continuation: continuation)
        break
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        summaryFailure = (candidate, error)
        if candidate.identity != profile.model.identity {
          logger.warning(
            "context summary model failed; trying the next model",
            metadata: ["session": "\(conversation.sessionID)", "model": "\(candidate.identity)", "error": "\(error)"])
        }
      }
    }
    let compactedSummary: String
    if let summary {
      let kept = min(policy.maximumSummaryCharacters, policy.maximumTranscriptCharacters)
      // A fitted window's summary is cut at its end: its start says what the
      // person wants.
      compactedSummary = String(policy.fitsWindow ? summary.prefix(kept) : summary.suffix(kept))
    } else {
      let failure = summaryFailure.map { "\($0.model.identity): \($0.error)" } ?? "no summary model was available"
      logger.warning(
        "context summary failed; compacting with a bounded transcript excerpt",
        metadata: ["session": "\(conversation.sessionID)", "error": "\(failure)"])
      compactedSummary = Self.fallbackSummary(
        existing: conversation.summary,
        transcript: boundedTranscript,
        maximumCharacters: min(policy.maximumSummaryCharacters, policy.maximumTranscriptCharacters)
      )
    }

    conversation.summary = compactedSummary
    let kept = Array(conversation.messages[splitIndex...])
    conversation.messages = continuing ? [.user(text: Self.continuingNote)] + kept : kept
    conversation.contextTokens = nil
    // The summary may have dropped memory updates; the next turn tells
    // again what the instructions do not hold.
    conversation.memorySeen = nil
    conversation.updatedAt = .now
    try await sessionStore.save(conversation)
    continuation.yield(.contextCompacted(removedMessages: splitIndex))
  }

  /// Keeps a bounded handoff when both summary routes fail, so a provider
  /// error cannot leave the oversized history in every subsequent request.
  private static func fallbackSummary(
    existing: String,
    transcript: String,
    maximumCharacters: Int
  ) -> String {
    let previousLimit = maximumCharacters / 3
    let previous = String(existing.suffix(previousLimit))
    let excerptLimit = max(0, maximumCharacters - previous.count - 160)
    let excerpt = String(transcript.suffix(excerptLimit))
    var sections: [String] = []
    if !previous.isEmpty {
      sections.append("Earlier summary tail (the beginning was omitted):\n\(previous)")
    }
    if !excerpt.isEmpty {
      sections.append("Earlier conversation excerpt (summary generation failed; details may be missing):\n\(excerpt)")
    }
    let result = sections.joined(separator: "\n\n")
    return String(result.suffix(maximumCharacters))
  }

  /// Estimates tokens for text appended after the provider's last exact usage
  /// count. UTF-8 bytes divided by two errs high for prose and keeps large
  /// code or tool outputs from skipping the next compaction.
  private static func estimatedTokens(in text: String) -> Int {
    text.utf8.count / 2
  }

  private func estimateContextAfterAppend(
    _ conversation: AgentConversation,
    from messageIndex: Int,
    base: Int?
  ) throws -> Int {
    guard let base else {
      return Self.estimatedTokens(in: try renderTranscript(conversation.messages, aiBoundary: aiBoundary))
    }
    let appended = Array(conversation.messages.dropFirst(messageIndex))
    let transcript = try renderTranscript(appended, aiBoundary: aiBoundary)
    return base + Self.estimatedTokens(in: transcript)
  }

  /// Tells the usage recorder about one request (docs/USAGE.md).
  private func report(
    _ request: AI.Request, usage: AI.Usage?, round: Int, attempt: Int, started: Date, sent: ContinuousClock.Instant,
    firstOutput: Duration?, ending: ModelCallObservation.Ending, receipt: ModelCallReceipt, compaction: Bool = false
  ) async {
    guard let usageRecorder else { return }
    await usageRecorder.record(ModelCallObservation(
      request: request, usage: usage, round: round, attempt: attempt, started: started, duration: .now - sent,
      firstOutput: firstOutput, ending: ending, served: await receipt.served, compaction: compaction))
  }

  private static func ending(of error: any Error) -> ModelCallObservation.Ending {
    if error is CancellationError || Task.isCancelled { return .cancelled }
    return .failed(error.localizedDescription)
  }

  private func generateSummary(
    _ prompt: String,
    with model: ModelBoard.Model,
    round: Int,
    continuation: AsyncThrowingStream<AgentEvent, any Error>.Continuation
  ) async throws -> String {
    let request = AI.Request(model: model, messages: [.user(text: prompt)])
    for attempt in 1...retryPolicy.maximumAttempts {
      try Task.checkCancellation()
      let receipt = ModelCallReceipt()
      let started = Date()
      let sent = ContinuousClock.now
      do {
        let response: AI.Response
        do {
          response = try await ModelCallReceipt.$current.withValue(receipt) { try await gateway.generate(request) }
        } catch {
          await report(
            request, usage: nil, round: round, attempt: attempt, started: started, sent: sent, firstOutput: nil,
            ending: Self.ending(of: error), receipt: receipt, compaction: true)
          throw error
        }
        await report(
          request, usage: response.usage, round: round, attempt: attempt, started: started, sent: sent,
          firstOutput: nil, ending: .completed, receipt: receipt, compaction: true)
        let summary = response.output.compactMap { output -> String? in
          guard case .text(let part) = output else { return nil }
          return part.text
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else { throw AgentHarnessError.emptySummary }
        return summary
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        if Task.isCancelled { throw CancellationError() }
        guard
          let aiError = error as? AI.AIError,
          attempt < retryPolicy.maximumAttempts,
          retryPolicy.shouldRetry(aiError)
        else {
          throw error
        }
        let delay = retryPolicy.delaySeconds(after: attempt)
        continuation.yield(
          .retrying(
            round: round,
            nextAttempt: attempt + 1,
            delaySeconds: delay,
            message: "Context summary with \(model.identity) failed: \(aiError.localizedDescription)"
          )
        )
        if delay > 0 { try await Task.sleep(for: .seconds(Int64(delay))) }
      }
    }
    throw AgentHarnessError.emptySummary
  }

  static func isUserMessage(_ message: AI.Message) -> Bool {
    if case .user = message { return true }
    return false
  }

  func renderTranscript(
    _ messages: [AI.Message],
    aiBoundary: AgentAIBoundary
  ) throws -> String {
    let entries = try messages.map { message in
      switch message {
      case .user(let inputs):
        let content = try inputs.map { input -> String in
          if case .text(let part) = input { return part.text }
          return try promptLibrary.render(section: "transcript.non-text-input")
        }.joined(separator: " ")
        return try promptLibrary.render(section: "transcript.user", values: ["content": content])
      case .assistant(let outputs):
        let content = try outputs.compactMap { output -> String? in
          switch output {
          case .text(let part): part.text
          case .call(let call):
            try promptLibrary.render(
              section: "transcript.tool-call",
              values: ["name": call.name, "arguments": aiBoundary.display(call.input)]
            )
          case .object(let value):
            try promptLibrary.render(
              section: "transcript.structured-output",
              values: ["content": aiBoundary.display(value)]
            )
          case .reasoning: nil
          case .image, .audio:
            try promptLibrary.render(section: "transcript.media-output")
          }
        }.joined(separator: " ")
        return try promptLibrary.render(
          section: "transcript.assistant",
          values: ["content": content]
        )
      case .toolResults(let results):
        return try results.map { result in
          try promptLibrary.render(
            section: "transcript.tool",
            values: ["identifier": result.id, "content": aiBoundary.display(result.output)]
          )
        }.joined(separator: "\n")
      }
    }
    return entries.joined(separator: try promptLibrary.render(section: "transcript.separator"))
  }
}
