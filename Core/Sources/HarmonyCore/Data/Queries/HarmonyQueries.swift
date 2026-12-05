import KwiftDB
import ModelBoard

/// Harmony's queries (docs/DATA.md). Each reads only the caller's rows.
enum HarmonyQueries {
  static var all: [QueryFunction] {
    [
      projects, conversations, conversationPage, conversation, projectItems, messages, command, preferences, models,
      artifacts, appData, BrowserFunctions.page, pages, files, workFolders, memories, memoryPages, memoryDocument, memoryHistory,
      modelLogins, modelLoginRequest, endpointAddresses, modelEndpoints, modelEndpointRequest, tunnelDevices, tunnelCalls, tunnelCall, tunnelJobs, tunnelJob, subagents, folderInstructions, search, account, apps, recording,
      pluginHooks, timers, librarianAsk, cloud,
    ] + ReviewQueries.all + InspectionQueries.all + AppFunctionQueries.all + BotQueries.all
  }

  /// One App's hooks (PLUGIN_ARCHITECTURE.md, Hooks).
  static let pluginHooks = QueryFunction(name: HarmonyQueryName.pluginHooks.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(PluginHookTarget.self, from: arguments)
    return try Check.answer(try await HarmonyRows(run).all(
      PluginHookRecord.self, where: [.equals("owner", owner), .equals("app", target.app)]))
  }

  /// One App's timers, by when they fire next (SCHEDULER.md).
  static let timers = QueryFunction(name: HarmonyQueryName.timers.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(PluginHookTarget.self, from: arguments)
    let timers = try await HarmonyRows(run).all(
      TimerRecord.self, where: [.equals("owner", owner), .equals("target", TimerRecord.Target.plugin), .equals("createdBy", target.app)])
    return try Check.answer(timers.sorted { ($0.nextRun, $0.timer) < ($1.nextRun, $1.timer) })
  }

  /// The account's Apps at their current version, then the catalog's Apps
  /// the account does not have.
  static let apps = QueryFunction(name: HarmonyQueryName.apps.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = HarmonyRows(run)
    let mine = try await rows.all(AppRecord.self, where: [.equals("owner", owner)])
    let versions = try await rows.all(AppVersionRecord.self, where: [.equals("owner", owner)])
    let catalog = try await rows.all(AppCatalogRecord.self)
    // Each App shows its publisher's name, kept once per publisher. A
    // database from before publishers (a server not yet updated, and the
    // app's replica of it) has no such table: the Apps still list, under
    // their publisher's id.
    let publisherRows: [PublisherRecord]
    do {
      publisherRows = try await rows.all(PublisherRecord.self)
    } catch FunctionFailure.missingTable(HarmonyTable.publishers.name) {
      publisherRows = []
    }
    var publishers: [String: (name: String, mayRename: Bool)] = [:]
    for publisher in publisherRows {
      publishers[publisher.publisher] = (publisher.name, try await PublisherMutations.mayRename(publisher, owner, rows))
    }
    var listings: [AppListing] = []
    for record in mine.sorted(by: { $0.name.lowercased() < $1.name.lowercased() }) {
      let kept = versions.filter { $0.app == record.app }.sorted { $0.uploaded > $1.uploaded }
      guard let current = kept.first(where: { $0.version == record.current }) else { continue }
      listings.append(AppListing(
        app: record.app, version: record.current, sha256: current.sha256, details: current.details, installed: true,
        enabled: record.enabled, builtIn: record.builtIn, versions: kept.map(\.version),
        sections: catalog.first { $0.app == record.app }?.sections ?? [],
        publisherName: publishers[current.details.publisher]?.name,
        canRenamePublisher: publishers[current.details.publisher]?.mayRename))
    }
    let installed = Set(mine.map(\.app))
    for offered in catalog where !installed.contains(offered.app) {
      listings.append(AppListing(
        app: offered.app, version: offered.version, sha256: offered.sha256, details: offered.details,
        installed: false, enabled: false,
        builtIn: false, versions: [], sections: offered.sections,
        publisherName: publishers[offered.details.publisher]?.name,
        canRenamePublisher: publishers[offered.details.publisher]?.mayRename))
    }
    return try Check.answer(listings)
  }

  static let account = QueryFunction(name: HarmonyQueryName.account.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = HarmonyRows(run)
    let record = try await rows.find(AccountRecord.Key(owner: owner))
    let custom = try await rows.all(PlanRecord.self, where: [])
    var standing = AccountStanding(account: record, custom: custom)
    standing.owner = owner
    return try Check.answer(standing)
  }

  /// The caller's context export state, or nothing when never recorded
  /// (docs/DATA.md, Context export).
  static let recording = QueryFunction(name: HarmonyQueryName.recording.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let row = try await HarmonyRows(run).find(RecordingRecord.Key(owner: owner))
    return try row.map(Check.answer) ?? .null
  }

  static let search = QueryFunction(name: HarmonyQueryName.search.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(MessageSearchQuery.self, from: arguments)
    return try Check.answer(try await MessageSearch.run(query, owner: owner, rows: HarmonyRows(run)))
  }

  static let projects = QueryFunction(name: HarmonyQueryName.projects.rawValue) { run, caller, _ in
    let owner = try caller.owner
    return try Check.answer(try await HarmonyRows(run).all(ProjectRecord.self, where: [.equals("owner", owner)]))
  }

  static let conversations = QueryFunction(name: HarmonyQueryName.conversations.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).conversationPage(owner: owner, after: nil, size: 50)
    return try Check.answer(rows.map(\.conversation))
  }

  static let conversationPage = QueryFunction(name: HarmonyQueryName.conversationPage.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(ConversationPageQuery.self, from: arguments)
    let rows = try await HarmonyRows(run).conversationPage(owner: owner, after: query.after, size: 51)
    return try Check.answer(ConversationPage(
      conversations: rows.prefix(50).map(\.conversation),
      next: rows.count > 50 ? rows[49].position : nil
    ))
  }

  static let conversation = QueryFunction(name: HarmonyQueryName.conversation.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(ConversationQuery.self, from: arguments)
    let row = try await HarmonyRows(run).find(ConversationRecord.Key(owner: owner, conversation: query.conversation))
    return try row.map(Check.answer) ?? .null
  }

  static let projectItems = QueryFunction(name: HarmonyQueryName.projectItems.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(ProjectItemsQuery.self, from: arguments)
    let rows = HarmonyRows(run)
    let named: [Condition] = [.equals("owner", owner), .equals("project", query.project)]
    let newest = [Order(column: "updated", direction: .descending)]
    let conversations = try await rows.projectConversationPage(owner: owner, project: query.project, size: 50)
    return try Check.answer(ProjectItems(
      conversations: conversations,
      artifacts: try await rows.all(ArtifactRecord.self, where: named, orderedBy: newest),
      pages: try await rows.all(PageRecord.self, where: named, orderedBy: [Order(column: "order")])
    ))
  }

  static let messages = QueryFunction(name: HarmonyQueryName.messages.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(MessagesQuery.self, from: arguments)
    let access = HarmonyRows(run)
    let named: [Condition] = [.equals("owner", owner), .equals("conversation", query.conversation)]
    var rows: [MessageRecord]
    if let latest = query.latest {
      rows = try await access.all(MessageRecord.self, where: named,
        orderedBy: [Order(column: "created", direction: .descending)], limit: max(latest, 1)
      ).reversed()
    } else {
      rows = try await access.all(MessageRecord.self, where: named, orderedBy: [Order(column: "created")])
    }
    // A streaming reply's text so far lives in its streams. Reading them here
    // records their keys, so every new chunk re-runs this query.
    let streams = await access.streams()
    for index in rows.indices where rows[index].state == .streaming {
      if case .stream(let id)? = rows[index].textStream {
        rows[index].text = try await streams.read(id).content
      }
      if case .stream(let id)? = rows[index].thinkingStream {
        let thinking = try await streams.read(id).content
        rows[index].thinking = thinking.isEmpty ? nil : thinking
      }
    }
    return try Check.answer(rows)
  }

  static let command = QueryFunction(name: HarmonyQueryName.command.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(CommandQuery.self, from: arguments)
    let row = try await HarmonyRows(run).find(CommandRecord.Key(owner: owner, command: query.command))
    return try row.map(Check.answer) ?? .null
  }

  static let preferences = QueryFunction(name: HarmonyQueryName.preferences.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let row = try await HarmonyRows(run).find(PreferencesRecord.Key(owner: owner))
    return try Check.answer(row ?? PreferencesRecord(owner: owner))
  }

  /// The catalog as the caller can use it: a provider whose models need a
  /// subscription login is unavailable until the caller links one
  /// (docs/DATA.md, Model logins).
  static let models = QueryFunction(name: HarmonyQueryName.models.rawValue) { run, caller, _ in
    let owner = try caller.owner
    return try Check.answer(try await AccountModels.providers(of: owner, in: HarmonyRows(run)))
  }

  // MARK: Library and memory

  static let artifacts = QueryFunction(name: HarmonyQueryName.artifacts.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).all(ArtifactRecord.self,
      where: [.equals("owner", owner)],
      orderedBy: [Order(column: "updated", direction: .descending)]
    )
    return try Check.answer(rows)
  }

  static let appData = QueryFunction(name: HarmonyQueryName.appData.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let query = try Check.arguments(AppDataQuery.self, from: arguments)
    try Check.id(query.app, "app")
    let rows = try await HarmonyRows(run).all(
      AppDataRecord.self, where: [.equals("owner", owner), .equals("app", query.app)],
      orderedBy: [Order(column: "key")])
    return try Check.answer(rows)
  }

  static let pages = QueryFunction(name: HarmonyQueryName.pages.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).all(PageRecord.self,
      where: [.equals("owner", owner)],
      orderedBy: [Order(column: "order")]
    )
    return try Check.answer(rows)
  }

  /// Every file without arguments; with ``FilesQuery``, one page of them
  /// (``HarmonyRows/filesPage(owner:query:)``).
  static let files = QueryFunction(name: HarmonyQueryName.files.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    guard arguments != .null else {
      let rows = try await HarmonyRows(run).all(FileRecord.self,
        where: [.equals("owner", owner)],
        orderedBy: [Order(column: "created", direction: .descending)]
      )
      return try Check.answer(rows.filter { $0.previewState == nil })
    }
    let query = try Check.arguments(FilesQuery.self, from: arguments)
    guard (1...FilesQuery.maximumLimit).contains(query.limit) else {
      throw FunctionFailure.refused("a files page holds 1 to \(FilesQuery.maximumLimit) files")
    }
    return try Check.answer(try await HarmonyRows(run).filesPage(owner: owner, query: query))
  }

  static let workFolders = QueryFunction(name: HarmonyQueryName.workFolders.rawValue) { run, caller, _ in
    let owner = try caller.owner
    return try Check.answer(try await HarmonyRows(run).all(WorkFolderRecord.self, where: [.equals("owner", owner)]))
  }

  static let memories = QueryFunction(name: HarmonyQueryName.memories.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).all(MemoryRecord.self,
      where: [.equals("owner", owner)],
      orderedBy: [Order(column: "created", direction: .descending)]
    )
    return try Check.answer(rows)
  }

  static let memoryPages = QueryFunction(name: HarmonyQueryName.memoryPages.rawValue) { run, caller, _ in
    let owner = try caller.owner
    return try Check.answer(try await HarmonyRows(run).all(MemoryPageRecord.self, where: [.equals("owner", owner)]))
  }

  static let memoryDocument = QueryFunction(name: HarmonyQueryName.memoryDocument.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let row = try await HarmonyRows(run).find(MemoryDocumentRecord.Key(owner: owner))
    return try row.map(Check.answer) ?? .null
  }

  static let memoryHistory = QueryFunction(name: HarmonyQueryName.memoryHistory.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).all(MemoryHistoryRecord.self,
      where: [.equals("owner", owner)],
      orderedBy: [Order(column: "entry", direction: .descending)]
    )
    return try Check.answer(rows)
  }

  static let modelLogins = QueryFunction(name: HarmonyQueryName.modelLogins.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).all(ModelLoginRecord.self, where: [.equals("owner", owner)])
    return try Check.answer(rows.sorted { ($0.order, $0.created) < ($1.order, $1.created) }.map(ModelLogin.init))
  }

  static let modelLoginRequest = QueryFunction(name: HarmonyQueryName.modelLoginRequest.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ModelLoginRequestTarget.self, from: arguments)
    let row = try await HarmonyRows(run).find(ModelLoginRequestRecord.Key(owner: owner, request: target.request))
    return try row.map(ModelLoginRequest.init).map(Check.answer) ?? .null
  }

  /// The addresses a computer may be asked to connect to for the caller's
  /// custom endpoints: those it holds, and those being checked through it
  /// (docs/apps Data, Custom endpoints). The computer's tunnel reads this
  /// and refuses every other address. It reads no login and no secret, so
  /// none syncs to that computer.
  static let endpointAddresses = QueryFunction(name: HarmonyQueryName.endpointAddresses.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(TunnelDeviceTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    guard try await rows.hasEndpoints() else { return try Check.answer([String]()) }
    let held = try await rows.all(
      ModelEndpointRecord.self, where: [.equals("owner", owner), .equals("device", target.device)])
    let checking = try await rows.endpointRequests(of: owner).filter {
      $0.device == target.device && !$0.state.isFinal
    }
    return try Check.answer(Set(held.map(\.address) + checking.map(\.address)).sorted())
  }

  /// The account's custom endpoints, without their keys.
  static let modelEndpoints = QueryFunction(name: HarmonyQueryName.modelEndpoints.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = HarmonyRows(run)
    let endpoints = try await rows.endpoints(of: owner)
    guard !endpoints.isEmpty else { return try Check.answer([ModelEndpoint]()) }
    let allowed = try await BotAccess.allows(.customEndpoints, owner: owner, rows: rows)
    return try Check.answer(endpoints.map { ModelEndpoint($0, allowed: allowed) })
  }

  static let modelEndpointRequest = QueryFunction(name: HarmonyQueryName.modelEndpointRequest.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ModelEndpointTarget.self, from: arguments)
    let request = try await HarmonyRows(run).endpointRequests(of: owner).first { $0.request == target.endpoint }
    return try request.map { try Check.answer($0) } ?? .null
  }

  static let tunnelDevices = QueryFunction(name: HarmonyQueryName.tunnelDevices.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
    return try Check.answer(rows.sorted { $0.created < $1.created }.map(TunnelDevice.init))
  }

  /// The caller's Cloud computer (docs/DATA.md, Where a conversation works).
  static let cloud = QueryFunction(name: HarmonyQueryName.cloud.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = HarmonyRows(run)
    let record = try await rows.find(CloudComputerRecord.Key(owner: owner))
    let device = try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)]).first(where: \.isCloud)
    return try Check.answer(CloudComputer(record: record, device: device))
  }

  static let tunnelCalls = QueryFunction(name: HarmonyQueryName.tunnelCalls.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(TunnelDeviceTarget.self, from: arguments)
    let rows = try await HarmonyRows(run).all(TunnelCallRecord.self,
      where: [.equals("owner", owner), .equals("device", target.device)],
      orderedBy: [Order(column: "created", direction: .ascending)]
    )
    return try Check.answer(rows.filter { $0.state != .done })
  }

  /// The sub-agents a conversation started, newest first (docs/DATA.md,
  /// Sub-agents).
  static let subagents = QueryFunction(name: HarmonyQueryName.subagents.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(SubagentsTarget.self, from: arguments)
    let rows = try await HarmonyRows(run).all(ConversationRecord.self,
      where: [.equals("owner", owner), .equals("parent", target.conversation)],
      orderedBy: [Order(column: "created", direction: .descending)]
    )
    return try Check.answer(rows)
  }

  /// What the conversation's folder told the agent, for the folder and
  /// computer it works on now; nil when nothing was loaded (docs/DATA.md,
  /// Folder instructions).
  static let folderInstructions = QueryFunction(name: HarmonyQueryName.folderInstructions.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(FolderInstructionsQuery.self, from: arguments)
    let rows = HarmonyRows(run)
    var loaded: FolderInstructions.Loaded?
    if try await rows.has(.folderInstructions),
      let conversation = try await rows.find(
        ConversationRecord.Key(owner: owner, conversation: target.conversation)),
      conversation.kind == .work,
      let row = try await rows.find(FolderInstructionsRecord.Key(owner: owner, conversation: target.conversation)),
      row.folder == conversation.folder, conversation.device.map({ $0 == row.device }) ?? true,
      !row.contents.isEmpty
    {
      loaded = FolderInstructions.Loaded(hasInstructions: row.text != nil, skills: row.skills.map(\.name))
    }
    return try Check.answer(loaded)
  }

  /// A conversation's script calls, newest first, at most 50 (docs/DATA.md,
  /// Background jobs).
  static let tunnelJobs = QueryFunction(name: HarmonyQueryName.tunnelJobs.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(TunnelJobsTarget.self, from: arguments)
    let rows = try await HarmonyRows(run).all(TunnelCallRecord.self,
      where: [.equals("owner", owner), .equals("conversation", target.conversation)],
      orderedBy: [Order(column: "created", direction: .descending)]
    )
    return try Check.answer(rows.filter(\.isScriptCall).prefix(50).map(\.withoutRequests))
  }

  /// The caller's newest script call whose id starts with `job`; nil when
  /// there is none.
  static let tunnelJob = QueryFunction(name: HarmonyQueryName.tunnelJob.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(TunnelJobTarget.self, from: arguments)
    let job = target.job.lowercased()
    guard !job.isEmpty else { return try Check.answer(Optional<TunnelCallRecord>.none) }
    let rows = try await HarmonyRows(run).all(TunnelCallRecord.self,
      where: [.equals("owner", owner)],
      orderedBy: [Order(column: "created", direction: .descending)]
    )
    return try Check.answer(rows.first {
      $0.isScriptCall && $0.call.hasPrefix(job)
    }?.withoutRequests)
  }

  /// One of the caller's calls by id, whatever its state; nil when there is
  /// none (a forwarded call's caller follows it until it is `done`).
  /// One of the caller's librarian asks (docs/DATA.md, Asking the
  /// librarian).
  static let librarianAsk = QueryFunction(name: HarmonyQueryName.librarianAsk.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(LibrarianAskTarget.self, from: arguments)
    return try Check.answer(try await HarmonyRows(run).find(LibrarianAskRecord.Key(owner: owner, ask: target.ask)))
  }

  static let tunnelCall = QueryFunction(name: HarmonyQueryName.tunnelCall.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(TunnelCallTarget.self, from: arguments)
    let record = try await HarmonyRows(run).find(TunnelCallRecord.Key(owner: owner, call: target.call))
    return try Check.answer(record?.withoutRequests)
  }
}
