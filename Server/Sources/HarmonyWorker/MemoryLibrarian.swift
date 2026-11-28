import Foundation
import HarmonyCore
import KwiftDB
import Logging
import ModelBoard

/// Keeps each person's memory: files what every finished exchange adds,
/// folds saved facts into the profile document, applies corrections and keeps
/// memory pages current (docs/DATA.md, Memory). V1's MemoryMiner, on the
/// person's memory model.
///
/// Jobs run one at a time in arrival order in ``run()``. Facts saved in a
/// burst wait ``foldDelay`` and are folded into the profile in one pass.
public actor MemoryLibrarian {
  /// How long a saved fact waits for others before the profile is rebuilt.
  public static let foldDelay: Duration = .seconds(20)
  /// The shortest exchange worth reading for memories.
  static let shortestExchange = 40
  /// How much of an exchange's end the librarian reads.
  static let longestExchange = 12_000

  private let server: SyncServer
  private let database: Database
  private let harness: AgentHarness
  private let prompts: AgentPromptLibrary
  private let resolve: @Sendable (ModelRoute?) throws -> ModelBoard.Model
  private let now: @Sendable () -> Int64
  private let jobs: AsyncStream<MemoryJob>
  private let sink: AsyncStream<MemoryJob>.Continuation
  /// Facts waiting to be folded, by owner.
  private var waiting: [String: [WaitingFact]] = [:]
  /// Each owner's last failed revoice, so a broken model does not burn
  /// tokens every minute, but a fixed login is tried at once.
  private var revoiceFailures: [String: RevoiceFailure] = [:]

  /// When a revoice failed, and the owner's logins as they were then.
  private struct RevoiceFailure {
    var at: Int64
    /// Each login's id and refresh token fingerprint: a new sign-in or a
    /// successful refresh changes it, and both mean the login works again.
    var logins: Set<String>
  }

  /// - Parameters:
  ///   - model: The model that does the work, given the person's memory
  ///     model (`preferences.backgroundModel`) or nil.
  public init(
    server: SyncServer,
    database: Database,
    harness: AgentHarness,
    prompts: AgentPromptLibrary,
    model: @escaping @Sendable (ModelRoute?) throws -> ModelBoard.Model,
    now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
  ) {
    self.server = server
    self.database = database
    self.harness = harness
    self.prompts = prompts
    self.resolve = model
    self.now = now
    (jobs, sink) = AsyncStream.makeStream(of: MemoryJob.self, bufferingPolicy: .unbounded)
  }

  /// Queues `job`.
  public nonisolated func enqueue(_ job: MemoryJob) {
    sink.yield(job)
  }

  /// Does the queued jobs until the calling task is cancelled. A job that
  /// fails is dropped; the facts it saved stay in `memories`.
  public func run() async {
    await withDiscardingTaskGroup { group in
      group.addTask { await self.scanVoices() }
      // Iterating an `AsyncStream` ends when the task is cancelled.
      for await job in jobs {
        if case .remember(let owner, let fact, let reason, let conversation) = job {
          guard wait(fact, reason: reason, from: conversation, for: owner) else { continue }
          group.addTask {
            do { try await Task.sleep(for: Self.foldDelay) } catch is CancellationError {
              // The worker is stopping: the facts are saved, and the next
              // fact for this owner folds them in.
              return
            } catch {
              Self.logger.error("memory fold wait failed", metadata: ["owner": "\(owner)", "error": "\(error)"])
              return
            }
            self.enqueue(.fold(owner: owner))
          }
        } else {
          let started = ContinuousClock.now
          do {
            try await perform(job)
            Self.logger.info("memory job done", metadata: Self.metadata(job, since: started))
          } catch {
            var metadata = Self.metadata(job, since: started)
            metadata["error"] = "\(error)"
            Self.logger.error("memory job failed", metadata: metadata)
          }
        }
      }
    }
  }

  private static let logger = Logger(label: "harmony.memory")

  private static func metadata(_ job: MemoryJob, since started: ContinuousClock.Instant) -> Logger.Metadata {
    let (kind, owner): (String, String) = switch job {
    case .mine(let owner, _, _): ("mine", owner)
    case .remember(let owner, _, _, _): ("remember", owner)
    case .fold(let owner): ("fold", owner)
    case .revise(let owner, _, _): ("revise", owner)
    case .revoice(let owner): ("revoice", owner)
    }
    return ["job": "\(kind)", "owner": "\(owner)", "ms": "\((ContinuousClock.now - started).milliseconds)"]
  }

  /// The model that works for `owner`: the background model, or the
  /// fallback model while a failed job runs again (``BackgroundModelChoice``).
  private func model(_ owner: String) async throws -> ModelBoard.Model {
    let preferences: PreferencesRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(PreferencesRecord.Key(owner: owner))
    }
    switch BackgroundModelChoice.current {
    case .background: return try resolve(preferences?.backgroundModel)
    case .fallback: return try resolve(preferences?.fallbackModel ?? preferences?.backgroundModel)
    }
  }

  /// The owner's fallback model when it is set and is not the background
  /// model itself; nil when there is nothing different to try.
  private func fallbackRoute(_ owner: String) async throws -> ModelRoute? {
    let preferences: PreferencesRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(PreferencesRecord.Key(owner: owner))
    }
    guard let fallback = preferences?.fallbackModel, fallback != preferences?.backgroundModel else { return nil }
    return fallback
  }

  /// Adds `fact`, from `conversation`, to the owner's waiting facts; true
  /// when no fold is scheduled for them yet.
  private func wait(_ fact: String, reason: String?, from conversation: String?, for owner: String) -> Bool {
    let first = waiting[owner] == nil
    waiting[owner, default: []].append(WaitingFact(text: fact, reason: reason ?? "", conversation: conversation))
    return first
  }

  private func perform(_ job: MemoryJob) async throws {
    // The job's model requests sign in with its account's logins.
    let scope: ModelLoginScope = switch job {
    case .mine(let owner, let conversation, _): ModelLoginScope(owner: owner, conversation: conversation)
    case .remember(let owner, _, _, _), .fold(let owner), .revise(let owner, _, _), .revoice(let owner): ModelLoginScope(owner: owner)
    }
    try await ModelLoginScope.$current.withValue(scope) {
      do {
        try await performOnce(job, owner: scope.owner)
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        // A job that failed on the background model runs once more on the
        // fallback model (docs/DATA.md, Background and fallback models).
        guard let fallback = try await fallbackRoute(scope.owner) else { throw error }
        var metadata = Self.metadata(job, since: .now)
        metadata["error"] = "\(error)"
        metadata["fallback"] = "\(fallback.provider)/\(fallback.model)"
        Self.logger.warning("memory job failed on the background model; running it on the fallback model", metadata: metadata)
        try await BackgroundModelChoice.$current.withValue(.fallback) {
          try await performOnce(job, owner: scope.owner)
        }
      }
    }
  }

  /// One attempt at `job` on the model ``BackgroundModelChoice`` names.
  private func performOnce(_ job: MemoryJob, owner: String) async throws {
    if case .revoice = job {
      // The rewrite itself.
    } else {
      try await performRevoiceIfNeeded(owner: owner)
    }
    try await performScoped(job)
  }

  /// Runs the rewrite the account needs, remembering failures whichever job
  /// found the mismatch so a broken memory model does not burn tokens.
  private func performRevoiceIfNeeded(owner: String) async throws {
    do {
      try await revoiceIfNeeded(owner: owner)
      revoiceFailures[owner] = nil
    } catch {
      revoiceFailures[owner] = RevoiceFailure(at: now(), logins: await loginFingerprints(owner))
      throw error
    }
  }

  /// Each of the owner's logins as its id and a fingerprint of its refresh
  /// token; empty when they cannot be read, which the log says.
  private func loginFingerprints(_ owner: String) async -> Set<String> {
    do {
      let logins = try await WorkerReads.read(database) { rows in
        try await rows.all(ModelLoginRecord.self, where: [.equals("owner", owner)])
      }
      return Set(logins.map { "\($0.login):\($0.refresh.hashValue)" })
    } catch {
      Self.logger.warning("reading model logins failed", metadata: ["owner": "\(owner)", "error": "\(error)"])
      return []
    }
  }

  /// The account's personality, `Personality.standard` when unset.
  private func personality(_ owner: String) async throws -> Personality {
    let preferences: PreferencesRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(PreferencesRecord.Key(owner: owner))
    }
    return preferences?.personality ?? .standard
  }

  /// Rewrites the owner's memory first when it is not in their personality's
  /// voice (docs/DATA.md, Personality): the voice decides how the model
  /// reads every fact, so it comes before whatever else was queued.
  private func revoiceIfNeeded(owner: String) async throws {
    let document: MemoryDocumentRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(MemoryDocumentRecord.Key(owner: owner))
    }
    let current = try await personality(owner)
    guard document?.voice != current else { return }
    // Memory not written yet has nothing to rewrite; its first write is in
    // the voice already.
    guard let document, !document.document.isEmpty else { return }
    try await revoice(owner: owner)
  }

  /// Rewrites the profile and the pages in the owner's personality, changing
  /// no fact (docs/DATA.md, Personality).
  private func revoice(owner: String) async throws {
    let voice = try await personality(owner)
    let reason = "The personality changed, so memory is written in its voice."
    let written = try await editProfile(
      owner: owner, task: "memory.task.revoice", prompt: "memory.prompt.revoice", values: [:],
      reason: reason, origin: nil
    ) { document in
      document.isEmpty ? nil : [MemoryHistoryNote(
        detail: "Rewritten in the \(voice.rawValue) voice.", changes: "Rewritten in the \(voice.rawValue) voice.",
        reason: reason)]
    }
    guard written else { throw MemoryLibrarianError.revoiceDidNotWrite }
  }

  private func performScoped(_ job: MemoryJob) async throws {
    switch job {
    case .mine(let owner, let conversation, let exchange):
      try await mine(owner: owner, conversation: conversation, exchange: exchange)
    case .remember(let owner, let fact, let reason, let conversation):
      if wait(fact, reason: reason, from: conversation, for: owner) { try await fold(owner: owner) }
    case .fold(let owner):
      try await fold(owner: owner)
    case .revise(let owner, let instruction, let conversation):
      try await revise(owner: owner, instruction: instruction, from: conversation)
    case .revoice(let owner):
      // Queued in a scan or before other jobs: when the voice already
      // matches — a duplicate, or the rewrite another revoice did — there
      // is nothing to do.
      try await performRevoiceIfNeeded(owner: owner)
    }
  }

  // MARK: Mining

  /// Asks the memory model what the exchange adds, saves the new facts and
  /// files the page notes.
  private func mine(owner: String, conversation: String, exchange: String) async throws {
    guard exchange.count >= Self.shortestExchange else { return }
    let model = try await model(owner)
    let memory = try await snapshot(owner)
    let filed = FiledMemories()
    let tool = AgentTool<FileMemoriesInput, String>(name: "file_memories") { input in
      await filed.set(input)
      return "Filed."
    }
    let voice = try await personality(owner)
    _ = try await harness.ask(
      model: model,
      instructions: try prompts.render(section: "memory.mine", values: [:]) + "\n\n"
        + prompts.render(section: "memory.voice.\(voice.rawValue)", values: [:]),
      prompt: try prompts.render(section: "memory.prompt.mine", values: [
        "profile": memory.document.isEmpty ? "(none yet)" : memory.document,
        "pages": memory.pages.isEmpty ? "(none yet)" : memory.pages,
        "exchange": String(exchange.suffix(Self.longestExchange)),
      ]),
      tools: [tool],
      requiring: tool.name
    )
    guard let found = await filed.input else { return }
    for fact in found.facts {
      let content = fact.content.trimmingCharacters(in: .whitespacesAndNewlines)
      guard content.count >= 8, !MemoryText.looksSecret(content) else { continue }
      let record = MemoryRecord(
        owner: owner, memory: UUID().uuidString.lowercased(), text: content, reason: fact.reason ?? "",
        source: conversation, created: now())
      if try await server.call(.memoryRemember, MemoryRemember(record: record), answer: Bool.self) {
        _ = wait(content, reason: fact.reason, from: conversation, for: owner)
      }
    }
    for note in found.pages {
      try await updatePage(
        owner: owner, id: note.id, title: note.title, summary: note.summary, details: note.details, model: model,
        from: conversation)
    }
    if waiting[owner] != nil { try await fold(owner: owner) }
  }

  /// Adds `details`, learned in `conversation`, to a page, folding them into
  /// an existing one with the memory model, and points the profile at a new
  /// one.
  private func updatePage(
    owner: String, id: String, title: String, summary: String, details: String, model: ModelBoard.Model,
    from conversation: String
  ) async throws {
    let slug = MemoryText.slug(id.isEmpty ? title : id)
    guard !slug.isEmpty, details.count >= 20, !MemoryText.looksSecret(details) else { return }
    let key = MemoryPageRecord.Key(owner: owner, page: slug)
    let current = try await WorkerReads.read(database) { rows in try await rows.find(key) }
    var content = details
    if let current {
      let voice = try await personality(owner)
      content = try await harness.ask(
        model: model,
        instructions: try librarian("memory.task.fold-page", voice: voice),
        prompt: try prompts.render(section: "memory.prompt.fold-page", values: [
          "title": current.title, "content": current.content, "details": details,
        ])
      ).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !content.isEmpty else { return }
    }
    let at = now()
    let page = MemoryPageRecord(
      owner: owner, page: slug,
      title: current != nil && title.isEmpty ? current!.title : title,
      summary: current != nil && summary.isEmpty ? current!.summary : summary,
      content: content, created: current?.created ?? at, updated: at)
    guard !page.title.isEmpty else { return }
    try await server.call(.memoryPageWrite, MemoryPageWrite(
      page: page, detail: current == nil ? "Created from a conversation." : "Updated with detail from a conversation.",
      changes: details, reason: "Learned in a conversation.", conversation: conversation))
    if current == nil {
      _ = wait(
        "Memory page [[\(slug)]] \"\(page.title)\" holds the details on: \(page.summary)",
        reason: "A new memory page was created.", from: conversation, for: owner)
    }
  }

  // MARK: The profile

  /// Folds the owner's waiting facts into the profile, with one history
  /// entry for each conversation they came from, so no conversation is told
  /// its own facts (docs/DATA.md, Memory in prompts).
  private func fold(owner: String) async throws {
    guard let facts = waiting.removeValue(forKey: owner), !facts.isEmpty else { return }
    let list = facts.enumerated().map { "\($0.offset + 1). \($0.element.text)" }.joined(separator: "\n")
    let reasons = facts.map(\.reason).filter { !$0.isEmpty }
    var origins: [String?] = []
    for fact in facts where !origins.contains(fact.conversation) { origins.append(fact.conversation) }
    let history = origins.map { origin in
      let from = facts.filter { $0.conversation == origin }
      let reasons = from.map(\.reason).filter { !$0.isEmpty }
      return MemoryHistoryNote(
        detail: "Folded \(from.count) new \(from.count == 1 ? "fact" : "facts") into the profile.",
        changes: from.map { "- \($0.text)" }.joined(separator: "\n"),
        reason: reasons.isEmpty ? "Learned in a conversation." : reasons.map { "- \($0)" }.joined(separator: "\n"),
        conversation: origin)
    }
    try await editProfile(
      owner: owner, task: "memory.task.fold-facts", prompt: "memory.prompt.fold-facts", values: ["facts": list],
      reason: reasons.isEmpty ? "Learned in a conversation." : reasons.map { "- \($0)" }.joined(separator: "\n"),
      origin: origins.count == 1 ? origins[0] : nil
    ) { _ in history }
  }

  /// Applies a correction or a removal, asked for in `conversation`, to the
  /// profile.
  private func revise(owner: String, instruction: String, from conversation: String?) async throws {
    let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    let reason = "Harmony was told in a conversation that something it remembered was wrong or should go."
    try await editProfile(
      owner: owner, task: "memory.task.revise", prompt: "memory.prompt.revise", values: ["instruction": text],
      reason: reason, origin: conversation
    ) { current in
      current.isEmpty ? nil : [MemoryHistoryNote(
        detail: "Applied a correction: " + (text.count > 140 ? String(text.prefix(140)) + "…" : text),
        changes: text, reason: reason, conversation: conversation)]
    }
  }

  /// Runs the librarian on the profile with tools to keep the pages current
  /// and writes the profile it ends on. A hand edit made meanwhile wins: the
  /// edit is redone once on the new document, then given up.
  ///
  /// - Parameters:
  ///   - reason: Why, for the history entries of the pages it writes.
  ///   - origin: The conversation that caused the edit, for those entries;
  ///     nil when no single one did.
  ///   - history: The document's history entries, given the current
  ///     document, or nil to skip the edit.
  @discardableResult
  private func editProfile(
    owner: String, task: String, prompt: String, values: [String: String],
    reason: String, origin: String?,
    _ entries: (String) -> [MemoryHistoryNote]?
  ) async throws -> Bool {
    let model = try await model(owner)
    // The voice the model is writing in is read once and stamped with the
    // document. If the setting changes while the model works, the mismatch
    // that remains is exactly what the scanner rewrites next.
    let voice = try await personality(owner)
    for _ in 0..<2 {
      let memory = try await snapshot(owner)
      guard let notes = entries(memory.document) else { return false }
      var all = values
      all["profile"] = memory.document.isEmpty ? "(none yet)" : memory.document
      all["pages"] = memory.pages.isEmpty ? "(none)" : memory.pages
      let document = try await harness.ask(
        model: model,
        instructions: try librarian(task, voice: voice) + "\n\n" + prompts.render(section: "memory.librarian.pages", values: [:]),
        prompt: try prompts.render(section: prompt, values: all),
        tools: pageTools(owner: owner, reason: reason, origin: origin)
      ).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !document.isEmpty else { return false }
      let write = MemoryDocumentWrite(
        owner: owner, document: document, base: memory.version, voice: voice, history: notes, at: now())
      if try await server.call(.memoryDocumentWrite, write, answer: Bool.self) { return true }
    }
    return false
  }

  /// The librarian's instructions for `task`, in `voice` (docs/DATA.md,
  /// Personality).
  private func librarian(_ task: String, voice: Personality) throws -> String {
    try prompts.render(section: "memory.librarian", values: [
      "task": try prompts.render(section: task, values: [:]),
      "voice": try prompts.render(section: "memory.voice.\(voice.rawValue)", values: [:]),
    ])
  }

  /// `read_memory_page` and `update_memory_page`, for the librarian. Page
  /// writes carry the profile edit's reason, since a rewrite in a new voice
  /// is not day-to-day organizing, and the conversation that caused it.
  private func pageTools(owner: String, reason: String, origin: String?) -> [any AnyAgentTool] {
    let reader = MemoryTools(owner: owner, database: database)
    let server = server
    let now = now
    return [
      AgentTool<ReadMemoryPageInput, String>(name: "read_memory_page") { input in try await reader.readPage(input.id) },
      AgentTool<UpdateMemoryPageInput, String>(name: "update_memory_page") { input in
        let slug = MemoryText.slug(input.id)
        guard !slug.isEmpty else { return "A page needs a nonempty id." }
        guard input.content.count >= 20, !MemoryText.looksSecret(input.content) else {
          return "Rejected: the content is too short or looks like a secret."
        }
        let key = MemoryPageRecord.Key(owner: owner, page: slug)
        let existing: MemoryPageRecord? = try await WorkerReads.read(reader.database) { rows in try await rows.find(key) }
        let at = now()
        let newTitle = input.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let newSummary = input.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard existing != nil || (!newTitle.isEmpty && !newSummary.isEmpty) else {
          return "To create a page, provide its title and summary."
        }
        var page = existing ?? MemoryPageRecord(
          owner: owner, page: slug, title: newTitle, summary: newSummary, content: "", created: at, updated: at)
        if !newTitle.isEmpty { page.title = newTitle }
        if !newSummary.isEmpty { page.summary = newSummary }
        page.content = input.content
        page.updated = at
        try await server.call(.memoryPageWrite, MemoryPageWrite(
          page: page,
          detail: existing == nil ? "Created while organizing memory." : "Updated to match a memory change.",
          changes: input.content,
          reason: reason, conversation: origin))
        return "\(existing == nil ? "Created" : "Updated") page [[\(page.page)]]."
      },
    ]
  }

  /// Every minute, queues a rewrite for every account whose memory is not
  /// in its personality's voice (docs/DATA.md, Personality). This is what
  /// makes switching the personality in settings — and memory written
  /// before voices existed — rewrite on its own.
  private func scanVoices() async {
    while !Task.isCancelled {
      do {
        let (documents, preferences) = try await WorkerReads.read(database) { rows in
          (
            try await rows.all(MemoryDocumentRecord.self, where: []),
            try await rows.all(PreferencesRecord.self, where: [])
          )
        }
        let personalities = Dictionary(uniqueKeysWithValues: preferences.map { ($0.owner, $0.personality ?? .standard) })
        for document in documents {
          guard !document.document.isEmpty else { continue }
          let personality = personalities[document.owner] ?? .standard
          guard document.voice != personality else { continue }
          // A rewrite that failed is tried again after an hour, not every
          // minute, unless the owner's logins changed since.
          if let failed = revoiceFailures[document.owner], now() - failed.at < 3_600_000,
             await loginFingerprints(document.owner) == failed.logins {
            continue
          }
          enqueue(.revoice(owner: document.owner))
        }
      } catch is CancellationError {
        return
      } catch {
        Self.logger.warning("voice scan failed", metadata: ["error": "\(error)"])
      }
      do {
        try await Task.sleep(for: .seconds(60))
      } catch is CancellationError {
        return
      } catch {
        Self.logger.warning("voice scan sleep failed", metadata: ["error": "\(error)"])
        return
      }
    }
  }

  /// The owner's profile, its version and the page index, as this
  /// instance's copy holds them.
  private func snapshot(_ owner: String) async throws -> (document: String, version: Int64, pages: String) {
    let document: MemoryDocumentRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(MemoryDocumentRecord.Key(owner: owner))
    }
    let pages = try await MemoryTools(owner: owner, database: database).pageIndex()
    return (document?.document ?? "", document?.version ?? 0, pages)
  }
}

/// Why a personality rewrite could not become durable.
enum MemoryLibrarianError: Error, CustomStringConvertible {
  /// The model ended empty, or a hand edit won the version check twice.
  case revoiceDidNotWrite

  var description: String {
    switch self {
    case .revoiceDidNotWrite: "the personality rewrite produced no durable document"
    }
  }
}
