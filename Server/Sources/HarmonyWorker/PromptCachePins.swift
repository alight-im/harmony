import HarmonyCore
import KwiftDB
import ModelBoard

/// Keeps a model's prompt cache warm while instructions, memory or tools
/// change (docs/DATA.md, The prompt prefix).
///
/// Providers cache a prompt's prefix per model, and every request that uses
/// it starts its lifetime over. Changing anything in the prefix (the tools,
/// the shared instructions, the memory in them) would throw away every warm
/// cache for that model. Instead, while a model's cache is warm, its replies
/// keep the prefix their cache was written with and get what changed with the
/// user's turn: the memory changes the conversation has not been told, and
/// the newer instructions whole when a deploy changed them. Tools added since
/// stay hidden. Once the cache has expired, the next reply sends the current
/// prefix, which becomes the pin.
enum PromptCachePins {
  /// What a prefix holds: the main memory or Work's (docs/DATA.md, Work
  /// memory), Work's tunnel tools when the conversation has a computer, and
  /// bash mode, which changes both instructions and tools
  /// (docs/BASH_MODE.md).
  struct Scope: Equatable {
    /// A Work conversation: its instructions hold Work memory.
    var work: Bool
    /// The conversation has a computer: its tools include the tunnel's.
    var computer: Bool
    var bash: Bool

    static let ordinary = Scope(work: false, computer: false, bash: false)
    /// A Work conversation with a computer.
    static let work = Scope(work: true, computer: true, bash: false)

    static func make(work: Bool, computer: Bool, bash: Bool) -> Scope {
      Scope(work: work, computer: computer, bash: bash)
    }
  }

  /// Fits `profile` to its model's pinned prefix, or pins the current one.
  /// `profile.tools` must already hold the run's tools. Records the pin with
  /// its lifetime started now.
  ///
  /// While the pin is warm, the reply keeps the pin's instructions and gets
  /// the memory changes made since they were written, other than the ones
  /// `memory.conversation` caused (`profile.memoryChanges`); the harness
  /// gives each only to a transcript that has not been told it. Instructions
  /// that changed otherwise come whole (`profile.instructionsUpdate`),
  /// written with the pin's memory so they stay the same while it is warm.
  static func pin(
    _ memory: MemoryTools, into profile: inout AgentProfile, harness: AgentHarness,
    on server: SyncServer, database: Database, at now: Int64, scope: Scope = .ordinary
  ) async throws -> PromptCacheRecord {
    let key = PromptCacheRecord.Key(owner: memory.owner, model: name(of: profile.model, scope: scope))
    let pinned: PromptCacheRecord? = try await WorkerReads.read(database) { rows in try await rows.find(key) }
    // A pin from before memory changes were counted cannot say which ones
    // its prefix lacks, so it is used as if it had expired.
    let warm = pinned.flatMap { $0.expires > now && $0.memoryEntries != nil ? $0 : nil }
    let snapshot = try await MemorySnapshot.read(
      owner: memory.owner, database: database, historyFrom: warm?.memoryEntries, work: scope.work)
    profile.memory = snapshot.memory.isEmpty ? nil : snapshot.memory
    var record: PromptCacheRecord
    if let warm, let base = warm.memoryEntries {
      record = warm
      let held = AgentMemory(profile: warm.profile, pages: warm.pages, work: scope.work)
      let instructions = try harness.instructions(section: profile.promptSection, memory: held.isEmpty ? nil : held)
      if instructions != warm.instructions { profile.instructionsUpdate = instructions }
      profile.memoryChanges = AgentMemoryChanges(
        base: base, end: snapshot.entries, changes: snapshot.changes(excluding: memory.conversation),
        work: scope.work)
      // The run's tools are the same for every run of this scope; when they
      // differ from the pin's, Harmony's tools changed (a deploy added or
      // removed one): the pin takes them, costing the cache one rewrite,
      // instead of hiding the new tools for as long as the pin is used.
      let current = try harness.toolNames(adding: profile.tools)
      if Set(current) == Set(warm.tools) {
        profile.toolNames = Set(warm.tools)
      } else {
        record.tools = current
      }
    } else {
      record = PromptCacheRecord(
        owner: key.owner, model: key.model,
        instructions: try harness.instructions(section: profile.promptSection, memory: profile.memory),
        profile: snapshot.memory.profile, pages: snapshot.memory.pages,
        tools: try harness.toolNames(adding: profile.tools), expires: now, updated: now,
        memoryEntries: snapshot.entries)
      profile.memoryChanges = AgentMemoryChanges(
        base: snapshot.entries, end: snapshot.entries, changes: [], work: scope.work)
    }
    profile.instructions = record.instructions
    record.expires = now + lifetime(of: profile.model)
    record.updated = now
    try await server.call(.promptCachePin, record)
    return record
  }

  /// Starts the pin's lifetime over after a reply's last request.
  static func touch(_ record: PromptCacheRecord, model: ModelBoard.Model, on server: SyncServer, at now: Int64) async throws {
    var record = record
    record.expires = now + lifetime(of: model)
    record.updated = now
    try await server.call(.promptCachePin, record)
  }

  /// How long the provider keeps an unused prompt, in milliseconds.
  ///
  /// Anthropic keeps what Harmony's cache markers cover for one hour (the AI
  /// SDK's default lifetime); OpenAI and the others keep a prefix for at
  /// least five minutes.
  static func lifetime(of model: ModelBoard.Model) -> Int64 {
    model.identity.provider == .anthropic ? 3_600_000 : 300_000
  }

  /// The pin's model key: the catalog identity, which names the model
  /// whatever service it runs on.
  static func name(of model: ModelBoard.Model) -> String {
    let identity = model.identity
    return [identity.provider.rawValue, "\(identity.family)", identity.variant.map { "\($0)" } ?? "", identity.version]
      .joined(separator: "/")
  }

  /// Keeps unlike tool prefixes separate in provider caches that use a key.
  static func cacheKey(_ key: String?, scope: Scope) -> String? {
    guard let key else { return key }
    return key + suffix(scope)
  }

  /// The persisted prompt-cache identity includes the tool scope.
  static func name(of model: ModelBoard.Model, scope: Scope) -> String {
    name(of: model) + suffix(scope)
  }

  /// `#work` for a Work conversation with a computer, `#work-memory` for
  /// one without, then `#bash` in bash mode.
  private static func suffix(_ scope: Scope) -> String {
    let work = scope.work ? (scope.computer ? "#work" : "#work-memory") : ""
    return work + (scope.bash ? "#bash" : "")
  }
}
