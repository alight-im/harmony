import AI
import Foundation
import HarmonyCore
import KwiftDB
import Logging
import ModelBoard

/// Names a conversation after its first reply (docs/DATA.md, Titles).
///
/// The title model (`preferences.titleModel`, else `fallbackModel`,
/// else the reply's own model) gets the exchange and answers with a title of
/// two to five words, with no subtitle. An answer that is empty or reads like a moderation
/// verdict is asked again, up to three times; when none works, the
/// conversation keeps the title its first message gave it.
public struct ConversationTitler: Sendable {
  /// One conversation to name.
  struct Job: Sendable {
    var owner: String
    var conversation: String
    /// The title it had when the reply began.
    var replacing: String
    var user: String
    var answer: String
    /// The model the reply ran with; nil for a title asked for again with
    /// no model of its own to fall back on.
    var replyModel: ModelBoard.Model?
    /// The assistant message that finished; a later title waits for it to
    /// stay the conversation's last message.
    var reply: String
    var timing: ConversationTitleSchedule.Timing
  }

  static let attempts = 3
  /// How much of each side of the exchange the title model reads.
  static let exchangePart = 2_000

  private let server: SyncServer
  private let database: Database
  private let harness: AgentHarness
  private let prompts: AgentPromptLibrary
  private let resolve: @Sendable (ModelRoute) throws -> ModelBoard.Model
  private let logger: Logger

  /// - Parameter model: The catalog model a stored route names.
  public init(
    server: SyncServer,
    database: Database,
    harness: AgentHarness,
    prompts: AgentPromptLibrary,
    model: @escaping @Sendable (ModelRoute) throws -> ModelBoard.Model,
    logger: Logger = Logger(label: "harmony.titles")
  ) {
    self.server = server
    self.database = database
    self.harness = harness
    self.prompts = prompts
    self.resolve = model
    self.logger = logger
  }

  /// Writes the job's title, or leaves the conversation's when no model
  /// gives one.
  func name(_ job: Job) async {
    if job.timing == .afterIdle {
      do { try await Task.sleep(for: ConversationTitleSchedule.idle) } catch { return }
      guard await isPaused(after: job) else { return }
    }
    let started = ContinuousClock.now
    let models = await models(for: job)
    guard !models.isEmpty else {
      logger.error("no model to title with", metadata: ["conversation": "\(job.conversation)"])
      return
    }
    for attempt in 0..<Self.attempts {
      guard !Task.isCancelled else { return }
      let model = models[min(attempt, models.count - 1)]
      do {
        let instructions = try prompts.render(section: "title")
        let prompt = try prompts.render(section: "title.prompt", values: [
          // The newest end: a long conversation is titled by where it went.
          "user": String(job.user.suffix(Self.exchangePart)),
          "assistant": String(job.answer.prefix(Self.exchangePart)),
        ])
        let answer = try await ModelUsageAttribution.$current.withValue(ModelUsageAttribution(purpose: .title)) {
          try await harness.ask(model: model, instructions: instructions, prompt: prompt, maximumRounds: 1)
        }
        guard let title = ConversationTitleText.cleaned(answer) else { continue }
        let written = try await server.call(.conversationTitle, ConversationTitleWrite(
          owner: job.owner, conversation: job.conversation, replacing: job.replacing, title: title
        ), answer: Bool.self)
        logger.info("conversation titled", metadata: [
          "conversation": "\(job.conversation)", "written": "\(written)",
          "ms": "\((ContinuousClock.now - started).milliseconds)",
        ])
        return
      } catch {
        logger.notice("title attempt failed", metadata: [
          "conversation": "\(job.conversation)", "attempt": "\(attempt + 1)", "error": "\(error)",
        ])
        // A known exhausted login cannot recover in this job. Still allow
        // another configured endpoint and retries of unusable title text.
        if attempt + 1 >= models.count, let failure = error as? AIError,
           case .service(let service) = failure, service.status == 429, service.kind == "model_login" {
          return
        }
      }
    }
  }

  /// Whether nothing was sent since the job's reply: the conversation is
  /// idle and that reply is still its last message. A new message makes
  /// its own reply schedule the next title.
  private func isPaused(after job: Job) async -> Bool {
    let key = ConversationRecord.Key(owner: job.owner, conversation: job.conversation)
    do {
      guard let conversation = try await WorkerReads.read(database, { rows in try await rows.find(key) }) else {
        return false
      }
      return conversation.runState == .idle && conversation.activeLeaf == job.reply
    } catch {
      logger.error("title check failed", metadata: ["conversation": "\(job.conversation)", "error": "\(error)"])
      return false
    }
  }

  /// The models to ask in order: the title model, the fallback title model,
  /// then the reply's, each once, skipping routes that do not resolve.
  private func models(for job: Job) async -> [ModelBoard.Model] {
    let key = PreferencesRecord.Key(owner: job.owner)
    let preferences: PreferencesRecord?
    do { preferences = try await WorkerReads.read(database) { rows in try await rows.find(key) } } catch {
      logger.error("reading title preferences failed; titling with the reply's model",
        metadata: ["owner": "\(job.owner)", "error": "\(error)"])
      preferences = nil
    }
    var chosen: [ModelBoard.Model] = []
    for route in [preferences?.titleModel, preferences?.fallbackModel].compactMap({ $0 }) {
      do { chosen.append(try resolve(route)) } catch {
        logger.notice("title model unavailable; skipping it", metadata: ["route": "\(route)", "error": "\(error)"])
      }
    }
    if let reply = job.replyModel { chosen.append(reply) }
    return Self.distinctModels(chosen)
  }

  /// The preferred endpoint distinguishes two routes for the same model.
  static func distinctModels(_ models: [ModelBoard.Model]) -> [ModelBoard.Model] {
    var candidates: [ModelBoard.Model] = []
    for model in models where !candidates.contains(where: {
      $0.identity == model.identity && $0.remoteIDs.first == model.remoteIDs.first
    }) {
      candidates.append(model)
    }
    return candidates
  }

  /// Names `conversation` again because the person asked (docs/DATA.md,
  /// Titles): from its active branch's user messages and last reply, at
  /// once, replacing whatever title it has, a rename included.
  func nameAgain(_ conversation: ConversationRecord) async {
    let branch: [MessageRecord]
    do {
      branch = try await WorkerReads.read(database) { rows in
        let messages = try await rows.all(MessageRecord.self, where: [
          .equals("owner", conversation.owner), .equals("conversation", conversation.conversation),
        ])
        let byID = Dictionary(messages.map { ($0.message, $0) }, uniquingKeysWith: { first, _ in first })
        var path: [MessageRecord] = []
        var next = conversation.activeLeaf
        while let id = next, let message = byID[id] {
          path.append(message)
          next = message.parent
        }
        return path.reversed()
      }
    } catch {
      logger.error("reading the conversation to title it again failed", metadata: [
        "conversation": "\(conversation.conversation)", "error": "\(error)",
      ])
      return
    }
    let asked = branch.filter { $0.role == .user }.map(\.text)
    guard !asked.isEmpty else { return }
    var replyModel: ModelBoard.Model?
    let lastReply = branch.last(where: { $0.role == .assistant })
    if let route = lastReply?.model ?? conversation.modelRoute {
      do { replyModel = try resolve(route) } catch {
        logger.notice("conversation model unavailable for titling", metadata: ["route": "\(route)", "error": "\(error)"])
      }
    }
    await name(Job(
      owner: conversation.owner, conversation: conversation.conversation, replacing: conversation.title,
      user: asked.joined(separator: "\n\n"),
      answer: lastReply?.text ?? "",
      replyModel: replyModel, reply: branch.last?.message ?? "", timing: .now))
  }
}
