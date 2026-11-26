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

  /// - Parameters:
  ///   - model: The model that does the work, given the person's memory
  ///     model (`preferences.memoryModel`) or nil.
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
      // Iterating an `AsyncStream` ends when the task is cancelled.
      for await job in jobs {
        if case .remember(let owner, let fact, let reason) = job {
          guard wait(fact, reason: reason, for: owner) else { continue }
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
    case .remember(let owner, _, _): ("remember", owner)
    case .fold(let owner): ("fold", owner)
    case .revise(let owner, _): ("revise", owner)
    }
    return ["job": "\(kind)", "owner": "\(owner)", "ms": "\((ContinuousClock.now - started).milliseconds)"]
  }

  /// The model that works for `owner`.
  private func model(_ owner: String) async throws -> ModelBoard.Model {
    let preferences: PreferencesRecord? = try await WorkerReads.read(database) { rows in
      try await rows.find(PreferencesRecord.Key(owner: owner))
    }
    return try resolve(preferences?.memoryModel)
  }

  /// Adds `fact` to the owner's waiting facts; true when no fold is
  /// scheduled for them yet.
  private func wait(_ fact: String, reason: String?, for owner: String) -> Bool {
    let first = waiting[owner] == nil
    waiting[owner, default: []].append(WaitingFact(text: fact, reason: reason ?? ""))
    return first
  }

  private func perform(_ job: MemoryJob) async throws {
    // The job's model requests sign in with its account's logins.
    let scope: ModelLoginScope = switch job {
    case .mine(let owner, let conversation, _): ModelLoginScope(owner: owner, conversation: conversation)
    case .remember(let owner, _, _), .fold(let owner), .revise(let owner, _): ModelLoginScope(owner: owner)
    }
    try await ModelLoginScope.$current.withValue(scope) { try await performScoped(job) }
  }

  private func performScoped(_ job: MemoryJob) async throws {
    switch job {
    case .mine(let owner, let conversation, let exchange):
      try await mine(owner: owner, conversation: conversation, exchange: exchange)
    case .remember(let owner, let fact, let reason):
      if wait(fact, reason: reason, for: owner) { try await fold(owner: owner) }
    case .fold(let owner):
      try await fold(owner: owner)
    case .revise(let owner, let instruction):
      try await revise(owner: owner, instruction: instruction)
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
    _ = try await harness.ask(
      model: model,
      instructions: try prompts.render(section: "memory.mine", values: [:]),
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
        _ = wait(content, reason: fact.reason, for: owner)
      }
    }
    for note in found.pages {
      try await updatePage(owner: owner, id: note.id, title: note.title, summary: note.summary, details: note.details, model: model)
    }
    if waiting[owner] != nil { try await fold(owner: owner) }
  }

  /// Adds `details` to a page, folding them into an existing one with the
  /// memory model, and points the profile at a new one.
  private func updatePage(
    owner: String, id: String, title: String, summary: String, details: String, model: ModelBoard.Model
  ) async throws {
    let slug = MemoryText.slug(id.isEmpty ? title : id)
    guard !slug.isEmpty, details.count >= 20, !MemoryText.looksSecret(details) else { return }
    let key = MemoryPageRecord.Key(owner: owner, page: slug)
    let current = try await WorkerReads.read(database) { rows in try await rows.find(key) }
    var content = details
    if let current {
      content = try await harness.ask(
        model: model,
        instructions: try librarian("memory.task.fold-page"),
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
      changes: details, reason: "Learned in a conversation."))
    if current == nil {
      _ = wait(
        "Memory page [[\(slug)]] \"\(page.title)\" holds the details on: \(page.summary)",
        reason: "A new memory page was created.", for: owner)
    }
  }

  // MARK: The profile

  /// Folds the owner's waiting facts into the profile.
  private func fold(owner: String) async throws {
    guard let facts = waiting.removeValue(forKey: owner), !facts.isEmpty else { return }
    let list = facts.enumerated().map { "\($0.offset + 1). \($0.element.text)" }.joined(separator: "\n")
    let reasons = facts.map(\.reason).filter { !$0.isEmpty }
    try await editProfile(
      owner: owner, task: "memory.task.fold-facts", prompt: "memory.prompt.fold-facts", values: ["facts": list],
      changes: facts.map { "- \($0.text)" }.joined(separator: "\n"),
      reason: reasons.isEmpty ? "Learned in a conversation." : reasons.map { "- \($0)" }.joined(separator: "\n")
    ) { _ in
      "Folded \(facts.count) new \(facts.count == 1 ? "fact" : "facts") into the profile."
    }
  }

  /// Applies a correction or a removal to the profile.
  private func revise(owner: String, instruction: String) async throws {
    let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    try await editProfile(
      owner: owner, task: "memory.task.revise", prompt: "memory.prompt.revise", values: ["instruction": text],
      changes: text, reason: "Harmony was told in a conversation that something it remembered was wrong or should go."
    ) { current in
      current.isEmpty ? nil : "Applied a correction: " + (text.count > 140 ? String(text.prefix(140)) + "…" : text)
    }
  }

  /// Runs the librarian on the profile with tools to keep the pages current
  /// and writes the profile it ends on. A hand edit made meanwhile wins: the
  /// edit is redone once on the new document, then given up.
  ///
  /// - Parameters:
  ///   - changes: What the edit changes, for the history entry.
  ///   - reason: Why, for the history entry.
  ///   - detail: The history detail for a document, or nil to skip an empty one.
  private func editProfile(
    owner: String, task: String, prompt: String, values: [String: String],
    changes: String, reason: String,
    detail: (String) -> String?
  ) async throws {
    let model = try await model(owner)
    for _ in 0..<2 {
      let memory = try await snapshot(owner)
      guard let history = detail(memory.document) else { return }
      var all = values
      all["profile"] = memory.document.isEmpty ? "(none yet)" : memory.document
      all["pages"] = memory.pages.isEmpty ? "(none)" : memory.pages
      let document = try await harness.ask(
        model: model,
        instructions: try librarian(task) + "\n\n" + prompts.render(section: "memory.librarian.pages", values: [:]),
        prompt: try prompts.render(section: prompt, values: all),
        tools: pageTools(owner: owner)
      ).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !document.isEmpty else { return }
      let write = MemoryDocumentWrite(
        owner: owner, document: document, base: memory.version, detail: history, changes: changes, reason: reason,
        at: now())
      if try await server.call(.memoryDocumentWrite, write, answer: Bool.self) { return }
    }
  }

  /// The librarian's instructions for `task`.
  private func librarian(_ task: String) throws -> String {
    try prompts.render(section: "memory.librarian", values: ["task": try prompts.render(section: task, values: [:])])
  }

  /// `read_memory_page` and `update_memory_page`, for the librarian.
  private func pageTools(owner: String) -> [any AnyAgentTool] {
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
          reason: "Kept day-to-day memory concise and current."))
        return "\(existing == nil ? "Created" : "Updated") page [[\(page.page)]]."
      },
    ]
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
