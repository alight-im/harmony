import KwiftDB

/// The tables of Harmony's database (docs/DATA.md).
///
/// Each case knows its schema. The server creates every table at start with
/// `HarmonySchema.install`; replicas learn the tables through sync.
public enum HarmonyTable: String, CaseIterable, Sendable {
  case projects
  case conversations
  case conversationIndex = "conversation_index"
  case pinnedConversations = "pinned_conversations"
  case projectConversationIndex = "project_conversation_index"
  case messages
  case commands
  case preferences
  case providers
  case files
  case artifacts
  case appData = "app_data"
  case pages
  case conversationContexts = "conversation_contexts"
  case workFolders = "work_folders"
  case memories
  case memoryPages = "memory_pages"
  case memoryDocuments = "memory_documents"
  case memoryHistory = "memory_history"
  case accounts
  case plans
  case defaultModels = "default_models"
  /// The subscription logins each account linked; their query leaves out
  /// the tokens.
  case modelLogins = "model_logins"
  /// Sign-ins in progress; their query leaves out the secrets.
  case modelLoginRequests = "model_login_requests"
  /// Custom endpoints, without their keys.
  case modelEndpoints = "model_endpoints"
  /// Custom endpoints being checked.
  case modelEndpointRequests = "model_endpoint_requests"
  /// Server-only: the keys, which no query reads.
  case modelSecrets = "model_secrets"
  /// Server-only: the memory each model's prompt cache was written with; no
  /// query reads it.
  case promptCaches = "prompt_caches"
  /// Server-written: what each Work conversation's folder told the agent.
  case folderInstructions = "folder_instructions"
  /// Debug builds' log lines until the server has logged them; no query reads it.
  case deviceLogs = "device_logs"
  /// The computers each account set up to run Work's tools; their query
  /// leaves out the key hash.
  case tunnelDevices = "tunnel_devices"
  /// Each account's Cloud computer: what the person wants of its sandbox and
  /// where it is.
  case cloudComputers = "cloud_computers"
  /// Tool calls sent to those computers.
  case tunnelCalls = "tunnel_calls"
  /// The message search index: one row per term of each message.
  case searchTerms = "search_terms"
  /// Server-only: how far indexing the messages from before the index got.
  case searchBackfill = "search_backfill"
  /// The account's Apps, which every device keeps installed while enabled.
  case apps
  /// Uploaded versions of each App, the five newest.
  case appVersions = "app_versions"
  /// Apps the server offers everyone.
  case appCatalog = "app_catalog"
  /// Context export sessions (docs/DATA.md, Context export).
  case recordings
  /// Hooks Apps' plugins registered (PLUGIN_ARCHITECTURE.md, Hooks).
  case pluginHooks = "plugin_hooks"
  /// The scheduler's timers (SCHEDULER.md).
  case timers
  /// Owner-scoped bot definitions (BOTS.md).
  case bots
  /// Ordered, owner-scoped activity references, independent of Chat history.
  case botTasks = "bot_tasks"
  /// Durable, server-written Agent Bot wake requests, separate from plugin runs.
  case botWakes = "bot_wakes"
  /// The scheduler's runs: timers' plugin runs and hook runs (SCHEDULER.md).
  case scheduledRuns = "scheduled_runs"
  /// Requests Work scripts made of the librarian (docs/DATA.md, Asking the
  /// librarian).
  case librarianAsks = "librarian_asks"
  /// Server-only: the outside sign-in identities and the Harmony account each
  /// signs in as (docs/DATA.md, Sign-in); no query reads it.
  case accountIdentities = "account_identities"
  /// The account's code review settings (REVIEW.md, Settings).
  case reviewSettings = "review_settings"
  case linkedAppSettings = "linked_app_settings"
  /// Code reviews, from request to publication (REVIEW.md, The pipeline).
  case codeReviews = "code_reviews"
  /// Hooks other Alight services called for the account (docs/HOOKS.md).
  case hookRequests = "hook_requests"
  /// Server-only: the Alight programs each account's last token carried
  /// (docs/DATA.md, Sign-in); no query reads it.
  case accountPrograms = "account_programs"
  /// Reports sent from the apps' shake sheet (docs/DATA.md, Feedback
  /// reports); only `harmony-feedback-reports` reads it, for the CLI.
  case feedbackReports = "feedback_reports"
  /// Server-only: which feedback reports are resolved, and how (docs/DATA.md,
  /// Feedback reports); read only joined to its report.
  case feedbackResolutions = "feedback_resolutions"
  /// Who publishes Apps, and their names, for everyone (docs/DATA.md,
  /// Publishers).
  case publishers
  /// Every function of every published App version, for everyone, read a
  /// group's page at a time (docs/DATA.md, App functions).
  case appFunctions = "app_functions"
  /// One row per model request the server made, what it cost and why
  /// (docs/USAGE.md); read through `harmony-model-usage`.
  case modelUsage = "model_usage"

  /// The table's name in the catalog.
  public var name: String { rawValue }

  /// The table's columns, primary key and indexes.
  public var schema: TableSchema {
    get throws {
      switch self {
      case .projects: try HarmonyColumns.projects
      case .conversations: try HarmonyColumns.conversations
      case .conversationIndex, .pinnedConversations: try HarmonyColumns.navigation(self)
      case .projectConversationIndex: try HarmonyColumns.projectConversationIndex
      case .messages: try HarmonyColumns.messages
      case .commands: try HarmonyColumns.commands
      case .preferences: try HarmonyColumns.preferences
      case .providers: try HarmonyColumns.providers
      case .files: try HarmonyColumns.files
      case .artifacts: try HarmonyColumns.artifacts
      case .appData: try HarmonyColumns.appData
      case .pages: try HarmonyColumns.pages
      case .conversationContexts: try HarmonyColumns.conversationContexts
      case .workFolders: try HarmonyColumns.workFolders
      case .memories: try HarmonyColumns.memories
      case .memoryPages: try HarmonyColumns.memoryPages
      case .memoryDocuments: try HarmonyColumns.memoryDocuments
      case .memoryHistory: try HarmonyColumns.memoryHistory
      case .accounts: try HarmonyColumns.accounts
      case .plans: try HarmonyColumns.plans
      case .defaultModels: try HarmonyColumns.defaultModels
      case .modelLogins: try HarmonyColumns.modelLogins
      case .modelLoginRequests: try HarmonyColumns.modelLoginRequests
      case .modelEndpoints: try HarmonyColumns.modelEndpoints
      case .modelEndpointRequests: try HarmonyColumns.modelEndpointRequests
      case .modelSecrets: try HarmonyColumns.modelSecrets
      case .promptCaches: try HarmonyColumns.promptCaches
      case .folderInstructions: try HarmonyColumns.folderInstructions
      case .deviceLogs: try HarmonyColumns.deviceLogs
      case .tunnelDevices: try HarmonyColumns.tunnelDevices
      case .cloudComputers: try HarmonyColumns.cloudComputers
      case .tunnelCalls: try HarmonyColumns.tunnelCalls
      case .searchTerms: try HarmonyColumns.searchTerms
      case .searchBackfill: try HarmonyColumns.searchBackfill
      case .apps: try HarmonyColumns.apps
      case .appVersions: try HarmonyColumns.appVersions
      case .appCatalog: try HarmonyColumns.appCatalog
      case .recordings: try HarmonyColumns.recordings
      case .pluginHooks: try HarmonyColumns.pluginHooks
      case .timers: try HarmonyColumns.timers
      case .bots: try HarmonyColumns.bots
      case .botTasks: try HarmonyColumns.botTasks
      case .botWakes: try HarmonyColumns.botWakes
      case .scheduledRuns: try HarmonyColumns.scheduledRuns
      case .librarianAsks: try HarmonyColumns.librarianAsks
      case .accountIdentities: try HarmonyColumns.accountIdentities
      case .reviewSettings: try HarmonyColumns.reviewSettings
      case .linkedAppSettings: try HarmonyColumns.linkedAppSettings
      case .codeReviews: try HarmonyColumns.codeReviews
      case .hookRequests: try HarmonyColumns.hookRequests
      case .accountPrograms: try HarmonyColumns.accountPrograms
      case .feedbackReports: try HarmonyColumns.feedbackReports
      case .feedbackResolutions: try HarmonyColumns.feedbackResolutions
      case .publishers: try HarmonyColumns.publishers
      case .appFunctions: try HarmonyColumns.appFunctions
      case .modelUsage: try HarmonyColumns.modelUsage
      }
    }
  }
}

/// Creates Harmony's tables and upgrades compatible message schemas.
public enum HarmonySchema {
  /// Creates every table the catalog does not have yet, after upgrading a
  /// database that still has workspaces (`ProjectsUpgrade`).
  ///
  /// Existing message tables may acquire optional columns and the `blocks`
  /// list (initialized empty for legacy messages) without discarding rows.
  public static func install(into catalog: TableCatalog) async throws {
    try await ProjectsUpgrade.run(on: catalog)
    // The box's own logins and their usage, from before every account
    // linked its own (Model logins).
    for obsolete in ["provider_logins", "subscription_quotas"] {
      if let table = try await catalog.table(named: obsolete) { try await catalog.drop(table) }
    }
    let needsBotThreads = try await catalog.table(named: HarmonyTable.botTasks.name) == nil
    let needsPins = try await catalog.table(named: HarmonyTable.pinnedConversations.name) == nil
    let needsIndexBackfill = try await catalog.table(named: HarmonyTable.conversationIndex.name) == nil
    let needsProjectBackfill = try await catalog.table(named: HarmonyTable.projectConversationIndex.name) == nil
    for table in HarmonyTable.allCases {
      let schema = try table.schema
      if let existing = try await catalog.table(named: table.name) {
        if existing.schema != schema {
          guard isSupportedChange(of: table, from: existing.schema, to: schema) else {
            throw KwiftDBError.invalidSchema("table \(table.name) exists with another schema: existing=\(existing.schema), expected=\(schema)")
          }
          let rows = try await catalog.query(Query(table: existing))
          try await catalog.drop(existing)
          let replacement = try await catalog.create(schema)
          // A removed field leaves every row.
          let kept = Set(schema.columns.map(\.name))
          for row in rows {
            var fields = row.fields.filter { kept.contains($0.name) }
            if table == .messages, row["blocks"] == nil { fields.append(DocumentField("blocks", .list([]))) }
            try await catalog.insert(Document(fields), into: replacement)
          }
        }
      } else {
        _ = try await catalog.create(schema)
      }
    }
    if needsBotThreads { try await installBotThreads(in: catalog) }
    if needsPins { try await installPins(in: catalog) }
    // Once per upgrade: populate the ordered index using server-side rows.
    // Subsequent writes maintain entries transactionally through HarmonyRows.
    if needsIndexBackfill || needsProjectBackfill,
       let conversations = try await catalog.table(named: HarmonyTable.conversations.name),
       let index = try await catalog.table(named: HarmonyTable.conversationIndex.name),
       let projectIndex = try await catalog.table(named: HarmonyTable.projectConversationIndex.name) {
      for row in try await catalog.query(Query(table: conversations)) {
        let record = try ValueDecoder().decode(ConversationRecord.self, from: .document(row))
        guard record.isListed else { continue }
        if needsIndexBackfill {
          try await catalog.replace(Document(encoding: ConversationIndexRecord(record)), in: index)
        }
        if needsProjectBackfill, let entry = ProjectConversationIndexRecord(record) {
          try await catalog.replace(Document(encoding: entry), in: projectIndex)
        }
      }
    }
  }

  /// Read one owner and a bounded primary key range at a time on first install.
  /// This runs under the same schema-install transaction as table creation.
  private static func installPins(in catalog: TableCatalog) async throws {
    guard let source = try await catalog.table(named: HarmonyTable.conversations.name),
          let pins = try await catalog.table(named: HarmonyTable.pinnedConversations.name) else {
      throw KwiftDBError.invalidSchema("Missing tables for pinned conversations")
    }
    var owners: [Condition] = []
    while let row = try await catalog.query(Query(table: source, conditions: owners,
      orders: [Order(column: "owner")], limit: 1)).first {
      let owner = try row.decode(ConversationRecord.self).owner
      let matching = Condition.equals("owner", owner)
      var conditions = [matching]
      while true {
        let page = try await catalog.queryPage(Query(table: source, conditions: conditions,
          orders: [Order(column: "conversation")], limit: 128))
        for item in page where item["pinned"] != nil {
          if let entry = PinnedConversationRecord(try item.decode(ConversationRecord.self)) {
            try await catalog.replace(Document(encoding: entry), in: pins)
          }
        }
        guard page.count == 128, let last = page.last else { break }
        let cursor = try last.decode(ConversationRecord.self).conversation
        conditions = [matching, .compare(Comparison(column: "conversation", relation: .greater, value: .text(cursor)))]
      }
      owners = [.compare(Comparison(column: "owner", relation: .greater, value: .text(owner)))]
    }
  }

  /// Existing definitions predate private threads. Walk one owner and a bounded
  /// primary key page at a time, keeping any existing conversation intact.
  private static func installBotThreads(in catalog: TableCatalog) async throws {
    guard let bots = try await catalog.table(named: HarmonyTable.bots.name),
          let threads = try await catalog.table(named: HarmonyTable.conversations.name),
          let tasks = try await catalog.table(named: HarmonyTable.botTasks.name) else {
      throw KwiftDBError.invalidSchema("Bot tables are missing")
    }
    var owners: [Condition] = []
    while let row = try await catalog.query(Query(table: bots, conditions: owners,
      orders: [Order(column: "owner")], limit: 1)).first {
      let owner = try row.decode(BotRecord.self).owner
      let matching = Condition.equals("owner", owner)
      var conditions = [matching]
      while true {
        let page = try await catalog.queryPage(Query(table: bots, conditions: conditions,
          orders: [Order(column: "bot")], limit: 128))
        guard let last = page.last else { break }
        for item in page {
          let bot = try item.decode(BotRecord.self)
          let existing = try await catalog.query(Query(table: threads, conditions: [
            matching, .equals("conversation", bot.conversationID)
          ], limit: 1)).first
          let thread = try existing?.decode(ConversationRecord.self) ?? bot.newThread
          if existing == nil { try await catalog.insert(Document(encoding: thread), into: threads) }
          if bot.kind == .agent {
            let filters: [BotTaskFilter] = thread.runState == .idle ? [.all] : [.all, .running]
            for filter in filters {
              let entry = TaskPosition(thread, bot: bot.bot, filter: filter)
              try await catalog.replace(Document(encoding: entry), in: tasks)
            }
          }
        }
        let cursor = try last.decode(BotRecord.self).bot
        conditions = [matching, .compare(Comparison(column: "bot", relation: .greater, value: .text(cursor)))]
      }
      owners = [.compare(Comparison(column: "owner", relation: .greater, value: .text(owner)))]
    }
  }

  /// Only permits adding or removing optional fields, or adding the known
  /// legacy `blocks` field of `messages`, with unchanged keys and indexes.
  /// Fields both schemas have must be identical, including optionality.
  private static func isSupportedChange(of table: HarmonyTable, from old: TableSchema, to new: TableSchema) -> Bool {
    guard old.name == new.name, old.primaryKey == new.primaryKey, old.indexes == new.indexes else { return false }
    let expected = Dictionary(uniqueKeysWithValues: new.columns.map { ($0.name, $0) })
    let originalNames = Set(old.columns.map(\.name))
    return old.columns.allSatisfy { column in expected[column.name].map { $0 == column } ?? column.optional }
      && new.columns.allSatisfy {
        originalNames.contains($0.name) || $0.optional || (table == .messages && $0.name == "blocks" && $0.type == .list)
      }
  }
}
