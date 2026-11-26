import Foundation
import HarmonyCore
import KwiftDB
import Logging
import ModelBoard

/// Names a conversation after its first reply (docs/DATA.md, Titles).
///
/// The title model (`preferences.titleModel`, else `titleFallbackModel`,
/// else the reply's own model) gets the exchange and answers with a title of
/// at most six words. An answer that is empty or reads like a moderation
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
    /// The model the reply ran with.
    var replyModel: ModelBoard.Model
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
    for attempt in 0..<Self.attempts {
      let model = models[min(attempt, models.count - 1)]
      do {
        let answer = try await harness.ask(
          model: model,
          instructions: try prompts.render(section: "title"),
          prompt: try prompts.render(section: "title.prompt", values: [
            // The newest end: a long conversation is titled by where it went.
            "user": String(job.user.suffix(Self.exchangePart)),
            "assistant": String(job.answer.prefix(Self.exchangePart)),
          ]),
          maximumRounds: 1
        )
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
    for route in [preferences?.titleModel, preferences?.titleFallbackModel].compactMap({ $0 }) {
      do { chosen.append(try resolve(route)) } catch {
        logger.notice("title model unavailable; skipping it", metadata: ["route": "\(route)", "error": "\(error)"])
      }
    }
    return chosen + [job.replyModel]
  }
}
