import AI
import Foundation
import Kten
import ModelBoard

/// A named agent persona backed by an AI SDK model and a Markdown prompt section.
public struct AgentProfile: Sendable {
  /// The canonical model declaration used by the AI SDK router.
  public var model: ModelBoard.Model

  /// The heading name of the system prompt in `AgentPrompts.md`.
  public var promptSection: String

  /// How hard the model reasons, as the person chose for the conversation;
  /// nil leaves the model's default.
  public var reasoningEffort: ReasoningEffort?

  /// The key that sends requests sharing a prompt prefix to the same
  /// provider cache (OpenAI's `prompt_cache_key`); nil sends none.
  public var cacheKey: String?

  /// The models a reply moves to, in order, when its own model fails for good
  /// or runs out of retries; empty keeps the reply on its own model
  /// (docs/DATA.md, Background and fallback models).
  public var fallbackModels: [ModelBoard.Model] = []

  /// The maximum number of model responses allowed in one user turn; nil is unlimited.
  public var maximumToolRounds: Int?

  /// The history policy used before each model request.
  public var contextPolicy: AgentContextPolicy

  /// The model's context in tokens when it is too small for the whole
  /// history: each request then holds only the newest turns that fit; nil
  /// sends the history whole.
  public var smallContext: Int?

  /// The description of the project the conversation belongs to, given to the
  /// model through the `agent.project` prompt section; nil outside a project.
  public var projectDescription: String?

  /// What Harmony remembers about the person, given to the model through the
  /// `agent.memory` prompt section; nil leaves memory out.
  public var memory: AgentMemory?

  /// How the person wants to be talked to, given through the
  /// `agent.conversation-instructions` prompt section; nil leaves it out.
  public var conversationInstructions: ConversationInstructions?

  /// The HSR functions of a Work reply, given through the `agent.work`
  /// section (with the cached instructions) and the `agent.loaded-tools`
  /// section (after them, so loading never breaks the cache); nil outside
  /// Work.
  public var work: AgentWorkTools?
  /// Whether experimental bash mode is on for this reply (docs/BASH_MODE.md).
  public var bashMode = false
  /// Whether the conversation is a sub-agent's: its replies get the
  /// `agent.subagent` prompt (docs/DATA.md, Sub-agents).
  public var isSubagent = false
  /// The mount of its own a sub-agent works in, which its prompt names
  /// (docs/DATA.md, Mounts); nil when it shares the main agent's folder.
  public var ownMountPath: String?
  /// What the Work folder's `AGENTS.md` and skills tell the model, given
  /// through the `agent.folder-instructions` section at the end of the cached
  /// instructions; nil leaves it out (docs/DATA.md, Folder instructions).
  public var folderInstructions: FolderInstructions.Contents?
  /// Instructions after every other cached one, so they have the last word:
  /// what a Bot's computer is for.
  public var closing: String?
  /// Takes the events waiting for the reply's next step (messages sent
  /// into it, sub-agent reports, monitor output and endings), clearing them;
  /// nil when nothing can be (docs/DATA.md, Conversation events).
  public var steering: (@Sendable () async throws -> [ConversationEvent])?
  /// Answers whether a waiting event asks the tool the reply waits on to
  /// step aside now (``ConversationEvent/interrupts``). While tools run the
  /// harness asks it every ``AgentHarness/interruptionInterval`` and, once
  /// it answers true, raises ``AgentToolInterruption`` for the round's tools:
  /// a script or a wait then becomes a background job (docs/DATA.md,
  /// Steering). Nil never interrupts.
  public var interruption: (@Sendable () async throws -> Bool)?
  /// Asked after each round's tools have answered: true ends the run there,
  /// with ``AgentRunResult/handedOff`` set, instead of another model request,
  /// so the caller can continue the same transcript with another profile.
  /// Nil never hands off (docs/DATA.md, Chats that switch to Work).
  public var handoff: (@Sendable () async -> Bool)?

  /// The memory changes made after the memory `instructions` hold, given
  /// with the user's turn through the `agent.memory-update` section instead
  /// of in the instructions, so a cached prompt prefix stays valid. Each
  /// reaches the transcript once (``AgentConversation/memorySeen``); nil
  /// tells none and leaves what the transcript has been told as it is.
  public var memoryChanges: AgentMemoryChanges?

  /// The agent section as a model's cached prompt prefix holds it, used in
  /// place of rendering it now; nil renders it with `memory`.
  public var instructions: String?

  /// Newer instructions than `instructions`, given whole with the user's
  /// turn through the `agent.instructions-update` section, written with the
  /// memory `instructions` hold so the update stays the same while the
  /// prefix is cached. A transcript that already holds the same update does
  /// not get it again.
  public var instructionsUpdate: String?

  /// Observes each model request with its round before it is sent, for a
  /// context export session (docs/DATA.md, Context export); nil observes
  /// nothing. It must not throw: recording never fails a reply.
  public var requestObserver: (@Sendable (AI.Request, Int) async -> Void)?

  /// The only tools the model is offered, as a cached prefix lists them;
  /// nil offers every tool.
  public var toolNames: Set<String>?

  /// Tools for this run only, such as the memory tools bound to one person,
  /// added to the harness's own. Each needs its `tool.<name>` prompt section.
  public var tools: [any AnyAgentTool] = []

  /// Creates an agent persona without embedding prompt text in Swift code.
  public init(
    model: ModelBoard.Model,
    promptSection: String = AgentPromptLibrary.defaultAgentSection,
    maximumToolRounds: Int? = 24,
    contextPolicy: AgentContextPolicy? = nil,
    projectDescription: String? = nil
  ) {
    self.model = model
    self.promptSection = promptSection
    self.maximumToolRounds = maximumToolRounds.map { max(1, $0) }
    self.contextPolicy = contextPolicy ?? AgentContextPolicy.forModel(model.identity)
    self.projectDescription = projectDescription
  }
}

/// Controls how the harness summarizes a long conversation history.
public struct AgentContextPolicy: Sendable {
  /// The model's context window, in tokens. This is a capacity, not the
  /// history compaction threshold.
  public var contextLimitTokens: Int

  /// The history compaction target, in tokens. At or above this size,
  /// older messages become a summary before the next model request.
  public var compactAtTokens: Int

  /// The message count above which the harness compacts whatever the
  /// token count, for providers that report none.
  public var maximumMessages: Int

  /// The number of newest messages retained verbatim after summarization.
  public var recentMessagesToKeep: Int

  /// The models that summarize older messages, tried in order, then the
  /// reply's own model: a summary that fails on one is asked of the next.
  public var summaryModels: [ModelBoard.Model]

  /// The maximum transcript size passed into the summarization prompt.
  public var maximumTranscriptCharacters: Int

  /// The most of a summary that is kept.
  public var maximumSummaryCharacters = 80_000

  /// Whether the window is so little larger than the compaction target that
  /// every request is fitted to it: counted whole before it is sent, long
  /// tool results shortened, and the history compacted once more when the
  /// model says it is full (docs/apps Data, Custom endpoints).
  public var fitsWindow = false

  /// The policy of a custom endpoint's model of `tokens` whose reply takes
  /// the whole prompt or the light version: a fitted window up to
  /// ``EndpointContext/largestFitted``, else compaction at seven tenths.
  public static func endpoint(tokens: Int, summaryModels: [ModelBoard.Model]) -> AgentContextPolicy {
    guard tokens <= EndpointContext.largestFitted else {
      return AgentContextPolicy(
        contextLimitTokens: tokens, compactAtTokens: tokens / 10 * 7, summaryModels: summaryModels)
    }
    var policy = AgentContextPolicy(
      contextLimitTokens: tokens, compactAtTokens: tokens * EndpointContext.fittedCompaction / 100,
      summaryModels: summaryModels,
      // What the model itself can be asked to summarize.
      maximumTranscriptCharacters: tokens * 2)
    // At most an eighth of the window; less where the prompt leaves less.
    policy.maximumSummaryCharacters = tokens * 3 / 8
    policy.fitsWindow = true
    return policy
  }

  /// Creates a bounded history policy.
  public init(
    contextLimitTokens: Int = Self.defaultContextLimitTokens,
    compactAtTokens: Int = Self.defaultCompactAtTokens,
    maximumMessages: Int = 2_000,
    recentMessagesToKeep: Int = 16,
    summaryModels: [ModelBoard.Model] = [],
    maximumTranscriptCharacters: Int = 600_000
  ) {
    self.contextLimitTokens = max(1_000, contextLimitTokens)
    self.compactAtTokens = max(1_000, compactAtTokens)
    self.maximumMessages = max(2, maximumMessages)
    self.recentMessagesToKeep = max(2, min(recentMessagesToKeep, self.maximumMessages - 1))
    self.summaryModels = summaryModels
    self.maximumTranscriptCharacters = max(2_000, maximumTranscriptCharacters)
  }

  /// Context capacity shown for current models, whose windows are around one
  /// million tokens.
  public static let defaultContextLimitTokens = 1_000_000

  /// The general compaction target. Models that need an earlier target use
  /// forModel(_:) to select it.
  public static let defaultCompactAtTokens = 350_000

  /// The model-specific context capacity and compaction target.
  public static func forModel(_ model: ModelBoard.ModelIdentity) -> AgentContextPolicy {
    let isLunaWithEarlierCompaction = model.provider == .openAI
      && model.family == .gpt
      && model.variant == .luna
      && (model.version == "5.6" || model.version == "6")
    return AgentContextPolicy(
      contextLimitTokens: defaultContextLimitTokens,
      compactAtTokens: isLunaWithEarlierCompaction ? 256_000 : defaultCompactAtTokens)
  }

  /// The compaction target used to display older conversations before their
  /// next context update arrives.
  public static func compactAtTokens(for route: ModelRoute?) -> Int {
    guard let model = route?.model.lowercased(),
          model.hasSuffix("gpt-5.6-luna") || model.hasSuffix("gpt-6-luna")
    else { return defaultCompactAtTokens }
    return 256_000
  }

  /// The tokens a request's context held, from its `usage`: Anthropic counts
  /// cached input apart from `inputTokens`, the other providers within it.
  public static func contextTokens(_ usage: AI.Usage, provider: ModelBoard.Provider) -> Int? {
    guard let input = usage.inputTokens else { return nil }
    guard provider == .anthropic else { return input }
    return input + (usage.cacheReadTokens ?? 0) + (usage.cacheWriteTokens ?? 0)
  }
}

/// The durable message history and summary for one named agent session.
public struct AgentConversation: Codable, Sendable, Equatable {
  /// The stable conversation identifier supplied by the application.
  public var sessionID: String

  /// The canonical message history used by the AI SDK.
  public var messages: [AI.Message]

  /// A summary of older messages removed from the live history window.
  public var summary: String

  /// The time at which this conversation was first stored.
  public var createdAt: Date

  /// The time at which this conversation last changed.
  public var updatedAt: Date

  /// The model identity most recently selected for this session.
  public var lastModel: ModelBoard.ModelIdentity?

  /// How many tokens the last model request's context held, as its
  /// provider counted them; nil before the first and after a compaction.
  public var contextTokens: Int?

  /// The memory changes the transcript has been told; nil before any and
  /// after a compaction, which may have summarized them away.
  public var memorySeen: AgentMemorySeen?

  /// Creates an empty conversation for a future user turn.
  public init(sessionID: String, now: Date = .now) {
    self.sessionID = sessionID
    self.messages = []
    self.summary = ""
    self.createdAt = now
    self.updatedAt = now
    self.lastModel = nil
  }
}

/// A complete typed tool call after conversion from the AI SDK boundary.
public struct AgentToolCall: Codable, Sendable, Equatable {
  /// The identifier used to pair the call with its model-facing result.
  public var id: String

  /// The registered tool selected by the model.
  public var name: String

  /// Arguments decoded into Kten's typed value representation.
  public var arguments: KtenValue

  /// What the model said the call does, in a few words, for the person.
  public var purpose: String?

  /// The arguments as the person reads them, in the schema's order.
  public var fields: [ToolCallField]

  /// Creates a typed call record.
  public init(
    id: String, name: String, arguments: KtenValue, purpose: String? = nil, fields: [ToolCallField] = []
  ) {
    self.id = id
    self.name = name
    self.arguments = arguments
    self.purpose = purpose
    self.fields = fields
  }
}

/// A lifecycle update emitted while an agent turn is running.
public enum AgentEvent: Codable, Sendable {
  /// Begins a durable conversation turn.
  case started(runID: String, sessionID: String)

  /// Begins a model response round and retry attempt.
  case generationStarted(round: Int, attempt: Int)

  /// Adds generated text to the current response.
  case textDelta(round: Int, text: String)

  /// Adds private reasoning text to the current response.
  case reasoningDelta(round: Int, text: String)

  /// Announces a fully decoded tool invocation.
  case toolStarted(round: Int, call: AgentToolCall)

  /// Adds live output while a tool runs. It is display state only; the model
  /// receives the finished result.
  case toolOutput(round: Int, callID: String, text: String)

  /// Adds the lists a tool showed the person, before its result.
  case toolShown(round: Int, callID: String, lists: [ShownList])

  /// Reports a typed tool result.
  case toolFinished(round: Int, callID: String, output: KtenValue)

  /// Reports a failed tool operation that is returned to the model as an error value.
  case toolFailed(round: Int, callID: String, message: String)

  /// Reports provider usage for one completed model response.
  case usage(round: Int, value: AI.Usage)

  /// Reports a retry after a transient provider or transport failure.
  case retrying(round: Int, nextAttempt: Int, delaySeconds: Int, message: String)

  /// Reports successful history compaction.
  case contextCompacted(removedMessages: Int)
  /// How full the context is: the last request's tokens, the model's context
  /// capacity, and the separate history compaction target.
  case contextUsed(tokens: Int, contextLimit: Int, compactionTarget: Int)

  /// The reply took waiting events into its history, after `round`'s tool
  /// results or with its turn (round 0): the caller shows them in the reply
  /// (docs/DATA.md, Conversation events).
  case eventsTaken(round: Int, events: [ConversationEvent])

  /// Completes a turn with its final assistant response.
  case completed(AgentRunResult)
}

/// The final answer and usage figures for one user turn.
public struct AgentRunResult: Codable, Sendable {
  /// The conversation that received the user turn.
  public var sessionID: String

  /// User-facing text from the final assistant response.
  public var text: String

  /// The canonical identity of the model that completed the final round.
  public var model: ModelBoard.ModelIdentity

  /// The index in `AgentProfile.fallbackModels` that answered, or nil for
  /// the primary. Different endpoints can serve the same canonical model.
  public var fallbackIndex: Int?

  /// The number of model responses completed during the turn.
  public var rounds: Int

  /// Provider usage values, one for each completed model response.
  public var usage: [AI.Usage]

  /// Whether the run ended because ``AgentProfile/handoff`` asked it to,
  /// after a round's tools, rather than with a final answer.
  public var handedOff: Bool

  /// Creates a successful run result.
  public init(
    sessionID: String,
    text: String,
    model: ModelBoard.ModelIdentity,
    rounds: Int,
    usage: [AI.Usage],
    handedOff: Bool = false,
    fallbackIndex: Int? = nil
  ) {
    self.fallbackIndex = fallbackIndex
    self.sessionID = sessionID
    self.text = text
    self.model = model
    self.rounds = rounds
    self.usage = usage
    self.handedOff = handedOff
  }
}

/// A typed harness, persistence, prompt, or provider orchestration failure.
public enum AgentHarnessError: Error, Sendable, Equatable, LocalizedError {
  /// A conversation with this identifier already has a running turn.
  case activeRun(String)

  /// A tool's registered name is empty.
  case invalidToolName

  /// The registry contains more than one tool with the same name.
  case duplicateTool(String)

  /// A model requested a tool without a registered implementation.
  case unknownTool(String)

  /// A saved record is missing the expected Kten payload.
  case corruptSession(String)
  /// A stored transcript that does not decode, with the decoder's error.
  case unreadableSession(String, String)

  /// History exceeded its bound and no summary model was configured.
  case contextLimitExceeded(Int)

  /// The summary model returned no text; old history was retained.
  case emptySummary

  /// The run exhausted its configured number of model responses.
  case toolRoundLimit(Int)

  /// The model reached its length limit several times in a row without a
  /// tool call or a finished answer.
  case answerTooLong

  /// The model's window is full and compacting does not make room.
  case contextFull

  /// The newest message alone is longer than a small model takes.
  case messageTooLong(tokens: Int)

  /// A provider stream ended without a completed response.
  case missingCompletion

  /// The provider's safeguards stopped the named model's answer.
  case stoppedBySafeguards(SafeguardStop)

  /// The requested prompt section does not exist in the Markdown library.
  case missingPromptSection(String)

  /// A Markdown prompt still contains an unresolved interpolation marker.
  case unresolvedPromptValue(String)

  /// A tool has no matching description section in the prompt library.
  case missingToolDescription(String)


  /// The error text suitable for logs and a typed server response.
  public var errorDescription: String? {
    switch self {
    case .activeRun(let id): "A turn is already running for session \(id)."
    case .invalidToolName: "Tool names must not be empty."
    case .duplicateTool(let name): "The tool name \(name) is registered more than once."
    case .unknownTool(let name): "The model requested an unknown tool named \(name)."
    case .corruptSession(let id): "Stored conversation \(id) has an invalid Kten snapshot."
    case .unreadableSession(let id, let reason): "Stored conversation \(id) does not decode: \(reason)"
    case .contextLimitExceeded(let count):
      "Conversation history has \(count) messages and requires a summary model."
    case .emptySummary: "The summary model returned no text; conversation history was preserved."
    case .toolRoundLimit(let count): "The turn reached its limit of \(count) model rounds."
    case .answerTooLong:
      "The model reached its answer length limit several times in a row. Try again, or ask for a smaller part."
    case .contextFull:
      "This chat is more than the model can hold. Start a new chat or ask for a smaller part."
    case .messageTooLong(let tokens):
      "This message is longer than the model can hold (\(tokens) tokens). Send less, or choose a model with a larger context."
    case .missingCompletion: "The model stream ended without a completed response."
    case .stoppedBySafeguards(let stop): stop.text
    case .missingPromptSection(let name): "The Markdown prompt section \(name) does not exist."
    case .unresolvedPromptValue(let name): "The Markdown prompt still contains \(name)."
    case .missingToolDescription(let name): "The Markdown prompt library has no description for \(name)."
    }
  }
}
