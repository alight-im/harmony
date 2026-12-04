import Foundation
import HarmonyCore
import Logging
import ModelBoard

/// How a `ReplyWorker` runs.
public struct WorkerConfiguration: Sendable {
  /// This server instance's id, unique in its replication group.
  public var instance: String
  /// How long a reply on Cloud waits for the account's Cloud sandbox to come
  /// online after asking for it; nil when this server makes no Cloud
  /// computers, so a reply uses the Cloud tunnel only if one is registered
  /// (docs/DATA.md, Where a conversation works).
  public var cloudStartWait: Duration?
  /// The ids of the group's members that are up, this one included, in the
  /// leader's order (KiraDB spec section 9.5, `live`). Commands are spread
  /// across them.
  public var liveMembers: @Sendable () async -> [String]
  /// How a reply to `command` in `conversation` runs: model, prompts, limits.
  public var profile: @Sendable (CommandRecord, ConversationRecord?) async throws -> AgentProfile
  /// Milliseconds since 1970.
  public var now: @Sendable () -> Int64
  /// How often a running reply renews its lease, at most; see
  /// ``renewalInterval``.
  public var leaseRenewal: Duration
  /// How old a lease gets before its command counts as abandoned, in
  /// milliseconds (three election timeouts).
  public var leaseExpiry: Int64
  /// How long a queued command waits for the member it hashes to before any
  /// member takes it, in milliseconds (one election timeout).
  public var takeoverDelay: Int64
  /// How long streamed text is gathered before it is written.
  public var flushInterval: Duration
  /// Who keeps memory: replies get the tools that change it, and every
  /// finished exchange is handed over to be filed. Nil leaves only reading.
  public var librarian: MemoryLibrarian?
  /// Names a conversation after its first reply. Nil keeps the title its
  /// first message gave it.
  public var titler: ConversationTitler?
  /// Where each reply's timings go.
  public var logger: Logger
  /// Where attachments' bytes are read from; without one, a reply gets a
  /// note for each attachment instead of its contents.
  public var files: (any FileStore)?
  /// The tools that search and read the web; nil gives replies none.
  public var web: WebTools?
  /// List prices replies are charged at; nil charges nothing.
  public var prices: ModelPrices?
  /// Whether the server has Harmony's own OpenRouter key, so it serves
  /// OpenRouter's free models to accounts with no OpenRouter login.
  public var harmonyServes: Bool
  /// Resolves a saved model route, for the background model that summarizes
  /// a long history; nil summarizes with the reply's own model.
  public var resolveModel: (@Sendable (ModelRoute) throws -> ModelBoard.Model)?
  /// The root context export sessions write under
  /// (`HARMONY_EXPORTS_DIRECTORY`; docs/DATA.md, Context export); nil records
  /// nothing.
  public var exportsDirectory: URL?
  /// Archives idle conversations out of KwiftDB into cold blob storage; nil disables archival.
  public var archiver: ConversationArchiver?
  /// Inactivity period in milliseconds before an idle conversation is archived
  /// to cold storage (`0` disables automatic background archival), asked at
  /// every pass.
  public var coldAfterMs: @Sendable () -> Int64

  public init(
    instance: String,
    liveMembers: @escaping @Sendable () async -> [String],
    profile: @escaping @Sendable (CommandRecord, ConversationRecord?) async throws -> AgentProfile,
    now: @escaping @Sendable () -> Int64 = { Int64((Date().timeIntervalSince1970 * 1000).rounded()) },
    leaseRenewal: Duration = .seconds(5),
    leaseExpiry: Int64 = 30_000,
    takeoverDelay: Int64 = 1_500,
    flushInterval: Duration = .milliseconds(50),
    librarian: MemoryLibrarian? = nil,
    titler: ConversationTitler? = nil,
    logger: Logger = Logger(label: "harmony.worker"),
    files: (any FileStore)? = nil,
    web: WebTools? = nil,
    prices: ModelPrices? = nil,
    harmonyServes: Bool = false,
    resolveModel: (@Sendable (ModelRoute) throws -> ModelBoard.Model)? = nil,
    exportsDirectory: URL? = nil,
    archiver: ConversationArchiver? = nil,
    coldAfterMs: @escaping @Sendable () -> Int64 = { 0 },
    cloudStartWait: Duration? = nil
  ) {
    self.cloudStartWait = cloudStartWait
    self.resolveModel = resolveModel
    self.exportsDirectory = exportsDirectory
    self.archiver = archiver
    self.coldAfterMs = coldAfterMs
    self.prices = prices
    self.harmonyServes = harmonyServes
    self.instance = instance
    self.liveMembers = liveMembers
    self.profile = profile
    self.now = now
    self.leaseRenewal = leaseRenewal
    self.leaseExpiry = leaseExpiry
    self.takeoverDelay = takeoverDelay
    self.flushInterval = flushInterval
    self.librarian = librarian
    self.titler = titler
    self.logger = logger
    self.files = files
    self.web = web
  }

  /// How often a running reply renews its lease: ``leaseRenewal``, but never
  /// less often than three times per ``leaseExpiry``, so a live reply's lease
  /// never runs out while it streams.
  var renewalInterval: Duration {
    min(leaseRenewal, .milliseconds(leaseExpiry / 3))
  }
}

/// Which member a command belongs to: its id's FNV-1a hash over the live list.
///
/// The list is sorted first, so every member picks the same home however its
/// own view of the group orders the members.
enum CommandHome {
  static func member(for command: String, among members: [String]) -> String? {
    guard !members.isEmpty else { return nil }
    let members = members.sorted()
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in command.utf8 {
      hash ^= UInt64(byte)
      hash &*= 0x0000_0100_0000_01b3
    }
    return members[Int(hash % UInt64(members.count))]
  }
}
