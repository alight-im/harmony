import AlightPaperKit
import HarmonyCore
import KwiftDB

extension HarmonyConnection {
  /// The caller's projects.
  /// One page of an App's functions (docs/DATA.md, App functions).
  public nonisolated func appFunctions(_ query: AppFunctionsQuery) -> LiveQuery<AppFunctionsPage> {
    LiveQuery(connection: self, name: .appFunctions, arguments: query)
  }

  public nonisolated func projects() -> LiveQuery<[ProjectRecord]> {
    LiveQuery(connection: self, name: .projects, arguments: NoArguments())
  }

  /// The caller's conversations, most recently updated first.
  public nonisolated func conversations() -> LiveQuery<[ConversationRecord]> {
    LiveQuery(connection: self, name: .conversations, arguments: NoArguments())
  }

  /// An ordered 50-chat navigation page, starting after an optional cursor.
  public nonisolated func conversationPage(after cursor: String? = nil) -> LiveQuery<ConversationPage> {
    LiveQuery(connection: self, name: .conversationPage, arguments: ConversationPageQuery(after: cursor))
  }

  /// One conversation, without subscribing to the entire account.
  public nonisolated func conversation(_ id: String) -> LiveQuery<ConversationRecord?> {
    LiveQuery(connection: self, name: .conversation, arguments: ConversationQuery(conversation: id))
  }

  /// The conversations, artifacts and pages that belong to `project`.
  public nonisolated func items(of project: String) -> LiveQuery<ProjectItems> {
    LiveQuery(connection: self, name: .projectItems, arguments: ProjectItemsQuery(project: project))
  }

  /// Every message of `conversation`, a streaming reply's text so far included.
  public nonisolated func messages(in conversation: String) -> LiveQuery<[MessageRecord]> {
    LiveQuery(connection: self, name: .messages, arguments: MessagesQuery(conversation: conversation))
  }

  /// The newest `latest` messages of `conversation`, oldest first: the page
  /// a chat list keeps ready for each chat it shows.
  public nonisolated func messages(in conversation: String, latest: Int) -> LiveQuery<[MessageRecord]> {
    LiveQuery(connection: self, name: .messages, arguments: MessagesQuery(conversation: conversation, latest: latest))
  }

  /// One command and its state; `nil` until the server has it.
  public nonisolated func command(_ command: String) -> LiveQuery<CommandRecord?> {
    LiveQuery(connection: self, name: .command, arguments: CommandQuery(command: command))
  }

  /// The caller's preferences, or the defaults.
  public nonisolated func preferences() -> LiveQuery<PreferencesRecord> {
    LiveQuery(connection: self, name: .preferences, arguments: NoArguments())
  }

  /// The provider catalog the server publishes.
  public nonisolated func models() -> LiveQuery<[ProviderRecord]> {
    LiveQuery(connection: self, name: .models, arguments: NoArguments())
  }

  /// The caller's artifacts, most recently updated first.
  public nonisolated func artifacts() -> LiveQuery<[ArtifactRecord]> {
    LiveQuery(connection: self, name: .artifacts, arguments: NoArguments())
  }

  /// One app's durable values, sorted by key.
  public nonisolated func appData(app: String) -> LiveQuery<[AppDataRecord]> {
    LiveQuery(connection: self, name: .appData, arguments: AppDataQuery(app: app))
  }

  /// The caller's pages, in their `order`.
  public nonisolated func pages() -> LiveQuery<[PageRecord]> {
    LiveQuery(connection: self, name: .pages, arguments: NoArguments())
  }

  /// One App's hooks (PLUGIN_ARCHITECTURE.md, Hooks).
  public nonisolated func pluginHooks(app: String) -> LiveQuery<[PluginHookRecord]> {
    LiveQuery(connection: self, name: .pluginHooks, arguments: PluginHookTarget(app: app))
  }

  /// One App's timers, by when they fire next (SCHEDULER.md).
  public nonisolated func timers(app: String) -> LiveQuery<[TimerRecord]> {
    LiveQuery(connection: self, name: .timers, arguments: PluginHookTarget(app: app))
  }

  /// One page of the caller's files, newest first (``FilesQuery``): ask
  /// again with a larger limit for more.
  public nonisolated func files(_ query: FilesQuery) -> LiveQuery<FilesPage> {
    LiveQuery(connection: self, name: .files, arguments: query)
  }

  /// The folders Work conversations can act in.
  public nonisolated func workFolders() -> LiveQuery<[WorkFolderRecord]> {
    LiveQuery(connection: self, name: .workFolders, arguments: NoArguments())
  }

  /// A single definition, or nil before its first save.
  public nonisolated func bot(_ id: String) -> LiveQuery<BotRecord?> {
    LiveQuery(connection: self, name: .bot, arguments: BotTarget(id))
  }

  /// Current activity, definition, and schedule for one Bot.
  public nonisolated func botStatus(_ id: String) -> LiveQuery<BotTask?> {
    LiveQuery(connection: self, name: .botStatus, arguments: BotTarget(id))
  }

  /// One text page of a private Bot conversation, without hidden reasoning or tools.
  public nonisolated func botHistory(_ id: String, after: String? = nil) -> LiveQuery<BotHistoryPage> {
    LiveQuery(connection: self, name: .botHistory, arguments: BotHistoryQuery(id, after: after))
  }

  /// One live page of the account’s private Agent Bot conversations.
  public nonisolated func botTasks(after: String? = nil, filter: BotTaskFilter = .all) -> LiveQuery<BotTaskPage> {
    LiveQuery(connection: self, name: .botTasks, arguments: BotTaskQuery(after: after, filter: filter))
  }


  /// The facts kept about the caller, newest first.
  public nonisolated func memories() -> LiveQuery<[MemoryRecord]> {
    LiveQuery(connection: self, name: .memories, arguments: NoArguments())
  }

  /// The caller's memory pages.
  public nonisolated func memoryPages() -> LiveQuery<[MemoryPageRecord]> {
    LiveQuery(connection: self, name: .memoryPages, arguments: NoArguments())
  }

  /// The memory profile document and the backfill state; `nil` while there is none.
  public nonisolated func memoryDocument() -> LiveQuery<MemoryDocumentRecord?> {
    LiveQuery(connection: self, name: .memoryDocument, arguments: NoArguments())
  }

  /// The trail of edits to the profile and the pages, newest first.
  public nonisolated func memoryHistory() -> LiveQuery<[MemoryHistoryRecord]> {
    LiveQuery(connection: self, name: .memoryHistory, arguments: NoArguments())
  }

  /// The caller's linked model logins in rotation order, with their usage
  /// windows and no tokens.
  public nonisolated func modelLogins() -> LiveQuery<[ModelLogin]> {
    LiveQuery(connection: self, name: .modelLogins, arguments: NoArguments())
  }

  /// The custom endpoint addresses `device` may be asked to connect to.
  public nonisolated func endpointAddresses(_ device: String) -> LiveQuery<[String]> {
    LiveQuery(connection: self, name: .endpointAddresses, arguments: TunnelDeviceTarget(device: device))
  }

  /// The account's custom endpoints; empty from a server from before them.
  public nonisolated func modelEndpoints() -> LiveQuery<[ModelEndpoint]> {
    LiveQuery(connection: self, name: .modelEndpoints, arguments: NoArguments())
  }

  /// One custom endpoint being checked.
  public nonisolated func modelEndpointRequest(_ request: String) -> LiveQuery<ModelEndpointRequestRecord?> {
    LiveQuery(connection: self, name: .modelEndpointRequest, arguments: ModelEndpointTarget(endpoint: request))
  }

  /// The caller's tunnel computers, oldest first, without their key hashes.
  public nonisolated func tunnelDevices() -> LiveQuery<[TunnelDevice]> {
    LiveQuery(connection: self, name: .tunnelDevices, arguments: NoArguments())
  }

  /// The account's Cloud computer: its sandbox's state and its tunnel
  /// (docs/DATA.md, Where a conversation works).
  public nonisolated func cloud() -> LiveQuery<CloudComputer> {
    LiveQuery(connection: self, name: .cloud, arguments: NoArguments())
  }

  /// A computer's calls that are not done, oldest first.
  public nonisolated func tunnelCalls(_ device: String) -> LiveQuery<[TunnelCallRecord]> {
    LiveQuery(connection: self, name: .tunnelCalls, arguments: TunnelDeviceTarget(device: device))
  }

  /// A conversation's script calls, newest first (docs/DATA.md, Background jobs).
  public nonisolated func tunnelJobs(_ conversation: String) -> LiveQuery<[TunnelCallRecord]> {
    LiveQuery(connection: self, name: .tunnelJobs, arguments: TunnelJobsTarget(conversation: conversation))
  }

  /// The sub-agents a conversation started, newest first (docs/DATA.md, Sub-agents).
  public nonisolated func subagents(_ conversation: String) -> LiveQuery<[ConversationRecord]> {
    LiveQuery(connection: self, name: .subagents, arguments: SubagentsTarget(conversation: conversation))
  }

  /// What the conversation's folder told the agent; nil when nothing was
  /// loaded (docs/DATA.md, Folder instructions).
  public nonisolated func folderInstructions(_ conversation: String) -> LiveQuery<FolderInstructions.Loaded?> {
    LiveQuery(connection: self, name: .folderInstructions, arguments: FolderInstructionsQuery(conversation: conversation))
  }

  /// The newest script call a job name (the start of its id) names.
  public nonisolated func tunnelJob(_ job: String) -> LiveQuery<TunnelCallRecord?> {
    LiveQuery(connection: self, name: .tunnelJob, arguments: TunnelJobTarget(job: job))
  }

  /// One call by id, whatever its state; nil while the replica has none.
  public nonisolated func tunnelCall(_ call: String) -> LiveQuery<TunnelCallRecord?> {
    LiveQuery(connection: self, name: .tunnelCall, arguments: TunnelCallTarget(call: call))
  }

  /// A sign-in in progress; `nil` until the replica has it.
  public nonisolated func modelLoginRequest(_ request: String) -> LiveQuery<ModelLoginRequest?> {
    LiveQuery(connection: self, name: .modelLoginRequest, arguments: ModelLoginRequestTarget(request: request))
  }

  /// The messages with every word of `text`, newest first (docs/DATA.md, Search).
  public nonisolated func search(_ text: String) -> LiveQuery<MessageSearchResults> {
    LiveQuery(connection: self, name: .search, arguments: MessageSearchQuery(text: text))
  }

  /// Subscribes `name` and returns the stream of its raw results, the local
  /// value first, even while offline.
  ///
  /// The subscription ends when the stream does (its reader stops or is
  /// cancelled).
  func watch(_ name: HarmonyQueryName, arguments: any Encodable & Sendable) async throws -> AsyncStream<QueryUpdate> {
    let encoded = try ValueEncoder().encode(arguments)
    let query: Number
    do { query = try await replica.subscribe(name: name.rawValue, arguments: encoded) } catch {
      note(error)
      throw error
    }
    let (stream, continuation) = AsyncStream.makeStream(of: QueryUpdate.self, bufferingPolicy: .bufferingNewest(1))
    watchers[query] = continuation
    let housekeeping = housekeeping
    continuation.onTermination = { _ in housekeeping.yield(.endWatch(query)) }
    // The local value and readiness as they are now; later changes arrive as events.
    await publish(query)
    await flush()
    return stream
  }
}

/// The arguments of a query that takes none.
struct NoArguments: Encodable, Sendable {
  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encodeNil()
  }

}
