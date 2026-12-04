import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import KwiftDBQUIC
import Logging
import Observation

/// Everything one signed-in account's windows share: the sync connection, the
/// observable models on top of it and where the main surface is.
///
/// One is made per signed-in user and its replica lives in a directory of that
/// user's id, so another account never sees this one's rows. ``run()`` keeps
/// the connection and every model's subscriptions up until it is cancelled.
@MainActor
@Observable
final class AppModel {
  /// The sync connection.
  let connection: HarmonyConnection
  /// The conversations and projects, for the sidebar.
  let list: ConversationListModel
  /// The account's preferences.
  let preferences: PreferencesModel
  /// The models the server offers.
  let catalog: ModelCatalogModel
  /// The plugins and skills the Apps page lists.
  let apps = AppsLibrary()
  /// The stored files and artifacts the Library lists, kept for the whole
  /// session so the Library shows them at once every time it opens.
  let library: LibraryModel
  /// The memory profile, facts, pages and edit history, kept synced for the
  /// whole session so Memory and its history show at once, never loading.
  let memory: MemoryModel
  /// The account's pages as Paper shows them (docs/PAPER.md).
  let paper: PaperLibrary
  /// Where Paper on the main surface is, kept while other pages show.
  let paperNavigation = PaperNavigation()
  /// The folders Work conversations can act in.
  let workFolders: WorkFoldersModel
  /// The computers set up to run Work's tools.
  let tunnelDevices: TunnelDevicesModel
  /// The computer every new conversation, chat or Work, works on: a tunnel
  /// device, or `nil` for the server (Cloud). Picked in the Work controls
  /// and kept on this device, so the next conversation starts where the last
  /// one was (docs/DATA.md, Where a conversation works).
  var workDevice: String? = UserDefaults.standard.string(forKey: "work.device") {
    didSet { UserDefaults.standard.set(workDevice, forKey: "work.device") }
  }
  /// The Work folder last picked in the Work controls, kept on this device.
  var workFolder: String? = UserDefaults.standard.string(forKey: "work.folder") {
    didSet { UserDefaults.standard.set(workFolder, forKey: "work.folder") }
  }
  /// The folder a new conversation, chat or Work, is made with: the last
  /// picked while it is on ``workDevice``, else that computer's first
  /// folder, so a person who never picks one still gets one; nil when the
  /// computer has none (docs/DATA.md, Where a conversation works).
  var newConversationFolder: String? {
    let folders = workFolders.folders(on: workDevice)
    if let workFolder, folders.contains(where: { $0.path == workFolder }) { return workFolder }
    return folders.first?.path
  }
  /// What the next new conversation is, picked from the new-chat title:
  /// a chat, or Work in ``workFolder``.
  var newChatKind: ConversationKind = .chat
  /// The global mode from the sidebar title, kept on this device.
  var mode: AppMode = AppMode(rawValue: UserDefaults.standard.string(forKey: "app.mode") ?? "") ?? .chat {
    didSet {
      UserDefaults.standard.set(mode.rawValue, forKey: "app.mode")
      newChatKind = mode == .work ? .work : .chat
    }
  }
  /// Set while new conversations start temporary (out of history, teaching
  /// memory nothing), and whether their replies read memory.
  var newTemporary: TemporaryChat?
  /// The temporary conversation this device last started. Only this device
  /// lists it, at the top of the sidebar, so a stray tap elsewhere can come
  /// back to it; a new chat or quitting the app lets it go.
  var temporaryConversation: ConversationRecord?

  /// The conversations with a reply queued or running, the temporary one
  /// included; one leaving it means a reply finished.
  var replyingConversations: Set<String> {
    var replying = Set(list.conversations.filter { $0.runState != .idle }.map(\.conversation))
    if let temporary = temporaryConversation, temporary.runState != .idle { replying.insert(temporary.conversation) }
    return replying
  }
  /// Text the next new-chat composer starts with, set by "Try in chat";
  /// the composer takes it once.
  var pendingDraft: String?
  /// Files the next new-chat composer starts with, set by Paper's Ask AI;
  /// the composer takes them once.
  var pendingAttachments: [PendingAttachment] = []
  /// Where the connection is, for the offline and syncing banner.
  private(set) var connectionState: ConnectionState = .idle
  /// What the main surface shows. Each route is also remembered as its
  /// tab's last place, so switching back to a tab returns to it.
  var route: AppRoute? {
    didSet {
      if let route { tabRoutes[selectedTab] = route }
    }
  }

  /// Where each bottom-bar tab was last, restored when it is picked again.
  private var tabRoutes: [HarmonyTab: AppRoute] = [:]

  let minter: Minter
  /// Moves attachment bytes; nil where no server is dialed, such as previews.
  let files: FileTransfer?

  /// Preference changes waiting to be saved; `run()` saves them in order, so
  /// a change made from a sheet that then closes is still saved.
  private let preferenceEdits: AsyncStream<PreferenceEdit>
  private let preferenceEditSink: AsyncStream<PreferenceEdit>.Continuation

  /// Wraps an already built connection.
  init(connection: HarmonyConnection, minter: Minter = .system, files: FileTransfer? = nil) {
    self.connection = connection
    self.minter = minter
    self.files = files
    (preferenceEdits, preferenceEditSink) = AsyncStream.makeStream(of: PreferenceEdit.self, bufferingPolicy: .unbounded)
    list = ConversationListModel(connection: connection, minter: minter)
    preferences = PreferencesModel(connection: connection, minter: minter)
    catalog = ModelCatalogModel(connection: connection)
    workFolders = WorkFoldersModel(connection: connection, minter: minter)
    tunnelDevices = TunnelDevicesModel(connection: connection)
    library = LibraryModel(connection: connection)
    memory = MemoryModel(connection: connection, minter: minter)
    paper = PaperLibrary(connection: connection, minter: minter)
  }

  /// Opens `user`'s replica and dials `endpoint` with the Alight Account
  /// access token.
  ///
  /// Waits while an earlier model still has the replica open; ``close()`` it
  /// after ``run()`` returns.
  ///
  /// - Throws: When the replica's directory cannot be opened.
  static func open(user: String, endpoint: ServerEndpoint, session: SessionManager) async throws -> AppModel {
    let directory = replicaDirectory(user: user)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let replica = try await Replica.harmony(in: directory)
    let tracking: ConversationTracking
    do {
      tracking = try ConversationTracking(directory: directory)
    } catch {
      do { try await replica.close() } catch let closing {
        throw AppModelOpenError.closeAfterFailure(opening: "\(error)", closing: "\(closing)")
      }
      throw error
    }
    let trust: SyncTrust = endpoint.trustRoots.map { .roots(path: $0) } ?? .systemRoots
    let transport = QUICSyncTransport(replica: replica, host: endpoint.host, port: endpoint.port, trust: trust)
    let connection = HarmonyConnection(
      replica: replica, tracking: tracking, transport: transport, credentials: { try await session.token() })
    let files = FileTransfer(
      base: endpoint.filesBase, credentials: { try await session.token() },
      directory: URL.cachesDirectory.appending(path: "\(localDataFolder)/\(user)/files", directoryHint: .isDirectory))
    return AppModel(connection: connection, files: files)
  }

  private static let logger = Logger(label: "harmony.app")

  /// Both Mac apps can run at once. Each needs its own replica and sync
  /// identity; keep the regular Mac app's existing data in place.
  private static let localDataFolder: String = {
    #if targetEnvironment(macCatalyst)
      "Harmony Catalyst"
    #else
      "Harmony"
    #endif
  }()

  /// Where `user`'s replica lives.
  static func replicaDirectory(user: String) -> URL {
    URL.applicationSupportDirectory
      .appending(path: localDataFolder, directoryHint: .isDirectory)
      .appending(path: user, directoryHint: .isDirectory)
      .appending(path: "replica", directoryHint: .isDirectory)
  }

  /// Runs the connection and every model's subscriptions until cancelled.
  ///
  /// - Returns: The reason the replica's storage is corrupt, when that ended
  ///   the run; the replica must then be discarded and opened again.
  func run() async -> String? {
    await withTaskGroup(of: String?.self) { group in
      group.addTask {
        await self.connection.run()
        return await self.connection.storageCorruption
      }
      group.addTask { await self.list.run(); return nil }
      group.addTask { await self.preferences.run(); return nil }
      group.addTask { await self.catalog.run(); return nil }
      group.addTask { await self.workFolders.run(); return nil }
      group.addTask { await self.tunnelDevices.run(); return nil }
      group.addTask { await self.library.run(); return nil }
      group.addTask { await self.memory.run(); return nil }
      group.addTask { await self.observeConnection(); return nil }
      group.addTask { await self.observeModelLogins(); return nil }
      group.addTask { await self.observeAccount(); return nil }
      group.addTask { await self.observeRecording(); return nil }
      group.addTask { await self.apps.follow(self.connection, files: self.files); return nil }
      group.addTask { await self.savePreferenceEdits(); return nil }
      #if DEBUG
        group.addTask { await DebugDeviceLogs.shared.forward(through: self.connection); return nil }
        group.addTask { await MainThreadStallLog.watch(); return nil }
      #endif
      for await case let corruption? in group {
        group.cancelAll()
        return corruption
      }
      return nil
    }
  }

  /// Closes the account's replica; call it after ``run()`` returns.
  ///
  /// - Throws: When the replica's storage cannot be closed cleanly.
  func close() async throws {
    try await connection.close()
  }

  /// Saves `edit` to the account's preferences, which sync to every device.
  func save(_ edit: PreferenceEdit) {
    preferenceEditSink.yield(edit)
  }

  private func savePreferenceEdits() async {
    for await edit in preferenceEdits { await edit.apply(to: preferences) }
  }

  private func observeConnection() async {
    for await state in await connection.states() {
      connectionState = state
      Self.logger.info("connection", metadata: ["state": "\(state)"])
    }
  }

  // MARK: Model logins

  /// The providers this account has linked a login for.
  private(set) var linkedLoginProviders: Set<ModelLoginProvider> = []

  /// The catalog's providers this account can use now: available on the
  /// server, and, when a provider runs on the account's own login, linked.
  var usableProviders: [ProviderRecord] {
    catalog.availableProviders.filter { provider in
      ModelLoginProvider(catalogProvider: provider.provider).map(linkedLoginProviders.contains) ?? true
    }
  }

  private func observeModelLogins() async {
    do {
      for try await logins in connection.modelLogins().values {
        linkedLoginProviders = Set(logins.map(\.provider))
      }
    } catch {
      Self.logger.warning("model logins ended", metadata: ["error": "\(error)"])
    }
  }

  // MARK: Account

  /// The account's plan, entitlements and windows; nil until synced.
  private(set) var account: AccountStanding?
  /// Why following the account failed, when it did.
  private(set) var accountFailure: String?

  private func observeAccount() async {
    do {
      for try await standing in connection.account().values {
        account = standing
        accountFailure = nil
      }
    } catch is CancellationError {
      Self.logger.info("account stopped: cancelled")
    } catch {
      accountFailure = "\(error)"
      Self.logger.warning("account ended", metadata: ["error": "\(error)"])
    }
  }

  // MARK: Context export

  /// The account's context export state; nil until synced (docs/DATA.md,
  /// Context export).
  private(set) var recording: RecordingRecord?
  /// Why following the recording state failed, when it did.
  private(set) var recordingFailure: String?

  private func observeRecording() async {
    do {
      for try await state in connection.recording().values {
        recording = state
        recordingFailure = nil
      }
    } catch is CancellationError {
      Self.logger.info("recording stopped: cancelled")
    } catch {
      recordingFailure = "\(error)"
      Self.logger.warning("recording ended", metadata: ["error": "\(error)"])
    }
  }

  // MARK: Navigation

  /// Bumped on every request for a new chat, so asking again while the new-chat
  /// screen shows (and already holds a conversation) starts a fresh one.
  private(set) var homeVisit = 0

  /// Bumped to put the keyboard in the Work list's composer: on touch
  /// devices a new Work chat starts there, not on the new-chat screen.
  private(set) var workComposeRequests = 0

  /// Shows the new-chat screen; in Work mode on a touch device, the Work
  /// list with its composer focused, where new Work chats start.
  func startNewConversation() {
    if Platform.isTouchDevice, mode == .work {
      sectionTab = .work
      route = .work
      workComposeRequests += 1
      return
    }
    temporaryConversation = nil
    newChatKind = mode == .work ? .work : .chat
    homeVisit += 1
    if Platform.isTouchDevice { sectionTab = .assistant }
    route = .home
  }

  /// Shows the new-chat screen with `draft` in its composer.
  func startNewConversation(draft: String) {
    pendingDraft = draft
    startNewConversation()
  }

  /// Shows a conversation in its kind's part of the app: a chat stays in
  /// the touch section it was opened from (Home when it came from the Home
  /// recap, AlightBot when it came from the assistant or sidebar), while a
  /// Work conversation belongs to Codex. Without a kind the loaded list
  /// decides, which only holds its first page; the sidebar and search pass
  /// the kind.
  ///
  /// On touch devices a Work conversation opens on the Codex tab's own stack,
  /// pushed over the Work list (``workOpenRequest``), so its back button
  /// returns to the list like any conversation opened from it.
  func show(conversation id: String, project: String?, kind: ConversationKind?) {
    if Platform.isTouchDevice, kind == .work {
      sectionTab = .work
      mode = .work
      route = .work
      workOpenRequest = WorkOpenRequest(conversation: id, project: project)
      return
    }
    if let kind {
      if kind == .work {
        sectionTab = .work
      } else if Platform.isTouchDevice, selectedTab == .home {
        sectionTab = .home
      } else if Platform.isTouchDevice {
        sectionTab = .assistant
      } else {
        sectionTab = .assistant
      }
    }
    route = .conversation(id: id, project: project)
  }

  /// A Work conversation the Work list is asked to push; the list takes it
  /// (``takeWorkOpenRequest()``).
  private(set) var workOpenRequest: WorkOpenRequest?

  /// Hands the waiting Work conversation to the Work list, once.
  func takeWorkOpenRequest() -> WorkOpenRequest? {
    defer { workOpenRequest = nil }
    return workOpenRequest
  }

  /// Shows the new-chat screen with `draft` in its composer and
  /// `attachments` attached (PAPER.md, Ask AI).
  func startNewConversation(draft: String, attaching attachments: [PendingAttachment]) {
    pendingAttachments = attachments
    startNewConversation(draft: draft)
  }

  /// Shows an existing conversation.
  func open(_ conversation: ConversationRecord) {
    show(conversation: conversation.conversation, project: conversation.project, kind: conversation.kind)
  }

  // MARK: Tabs

  /// The tab the bar falls back to when the route is not one of the tabs'
  /// own roots: the last one picked, or the kind of the conversation just
  /// opened.
  private(set) var sectionTab: HarmonyTab = Platform.isTouchDevice ? .home : .assistant

  /// Which bottom-bar tab is lit for the current route.
  var selectedTab: HarmonyTab {
    switch route {
    case .overview: return .home
    case .work: return .work
    case .projects, .library, .apps, .images, .paper, .memory, .more: return .more
    // On touch devices the new-chat screen belongs to AlightBot: new Work
    // chats start from the Codex list's composer.
    case .home: return Platform.isTouchDevice || newChatKind != .work ? .assistant : .work
    case .conversation(let id, _):
      let record =
        list.conversations.first { $0.conversation == id }
        ?? (temporaryConversation?.conversation == id ? temporaryConversation : nil)
      guard let record else { return sectionTab }
      if record.kind == .work { return .work }
      return sectionTab == .home ? .home : .assistant
    case nil:
      return sectionTab
    }
  }

  /// What `tab` shows: the route when it is the live tab, else where it was
  /// left, else its root. Every tab stays loaded on its own page, so
  /// switching tabs never rebuilds a conversation.
  func route(for tab: HarmonyTab) -> AppRoute {
    if tab == selectedTab, let route { return route }
    if let last = tabRoutes[tab] { return last }
    switch tab {
    case .home: return .overview
    case .assistant: return .home
    case .work: return .work
    case .more: return .more
    }
  }

  /// Switches to a bottom-bar tab. Another tab returns to where it was last
  /// (its root the first time); tapping the tab you are already on goes to
  /// its root, and on AlightBot's new-chat screen keeps what is there (its
  /// draft included).
  func select(_ tab: HarmonyTab) {
    if tab != selectedTab, let last = tabRoutes[tab] {
      sectionTab = tab
      switch tab {
      case .home: mode = .chat
      case .assistant: mode = .chat
      case .work: mode = .work
      case .more: break
      }
      if last == .home {
        // The assistant's new-chat screen; the same visit, so it is not a
        // fresh new chat.
        temporaryConversation = nil
        newChatKind = .chat
      }
      route = last
      return
    }
    sectionTab = tab
    switch tab {
    case .home:
      mode = .chat
      route = .overview
    case .assistant:
      mode = .chat
      if route != .home { startNewConversation() }
    case .work:
      mode = .work
      route = .work
    case .more:
      route = .more
    }
  }
}
