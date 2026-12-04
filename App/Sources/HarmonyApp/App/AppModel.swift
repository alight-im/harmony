import AlightAccountUI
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
  /// The account that opened this replica. Its identity stays fixed for
  /// every operation, including transfers finishing during an account switch.
  let user: HarmonyUser
  let drafts: ComposerDrafts
  let workLocations: WorkLocations
  let decodedImages = DecodedImageCache()
  /// The sync connection.
  let connection: HarmonyConnection
  /// The conversations and projects, for the sidebar.
  let list: ConversationListModel
  /// The account's preferences.
  let preferences: PreferencesModel
  /// The models the server offers.
  let reviewSettings: ReviewSettingsModel
  let planStore = PlanStore()
  let passkeys = AlightAccountPasskeysModel(account: DeviceAccount.device.client)
  private(set) var modelLogins: [ModelLogin] = []
  private(set) var modelLoginsFailure: String?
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
  var workDevice: String? {
    get { workLocations.device }
    set { workLocations.device = newValue }
  }
  /// The Work folder last picked in the Work controls, kept on this device.
  var workFolder: String? {
    get { workLocations.folder }
    set { workLocations.folder = newValue }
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
      if let route {
        if route == .work, Platform.isTouchDevice { mode = .work }
        tabRoutes[selectedTab] = route
      }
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
  init(user: HarmonyUser, connection: HarmonyConnection, minter: Minter = .system, files: FileTransfer? = nil) {
    self.user = user
    self.drafts = ComposerDrafts(owner: user.id)
    self.workLocations = WorkLocations(owner: user.id)
    self.connection = connection
    self.minter = minter
    self.files = files
    (preferenceEdits, preferenceEditSink) = AsyncStream.makeStream(of: PreferenceEdit.self, bufferingPolicy: .unbounded)
    list = ConversationListModel(connection: connection, minter: minter)
    preferences = PreferencesModel(connection: connection, minter: minter)
    reviewSettings = ReviewSettingsModel(connection: connection)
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
  static func open(user: HarmonyUser, endpoint: ServerEndpoint, session: SessionManager) async throws -> AppModel {
    guard user.request.base == endpoint.filesBase else { throw SessionError.signedOut }
    let directory = replicaDirectory(user: user.id)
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
    let transport = QUICSyncTransport(replica: replica, host: endpoint.syncHost, port: endpoint.port, trust: trust)
    let connection = HarmonyConnection(
      replica: replica, tracking: tracking, transport: transport, credentials: { try await session.token(for: user) })
    let files = FileTransfer(
      base: endpoint.filesBase, credentials: { try await session.token(for: user) },
      directory: URL.cachesDirectory.appending(path: "\(localDataFolder)/\(user.id)/files", directoryHint: .isDirectory))
    let model = AppModel(user: user, connection: connection, files: files)
    await model.list.loadLocalPage(owner: user.id)
    await model.preferences.loadLocalPreferences(owner: user.id)
    return model
  }

  private static let logger = Logger(label: "harmony.app")

  /// Both Mac apps can run at once. Each needs its own replica and sync
  /// identity; keep the regular Mac app's existing data in place.
  static let localDataFolder: String = {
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
      group.addTask { await self.reviewSettings.run(); return nil }
      group.addTask { await self.paper.run(); return nil }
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
        modelLogins = logins
        modelLoginsFailure = nil
        linkedLoginProviders = Set(logins.map(\.provider))
      }
    } catch {
      if !Task.isCancelled { modelLoginsFailure = error.localizedDescription }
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
      sectionTab = .pinned(.work)
      route = .work
      workComposeRequests += 1
      return
    }
    temporaryConversation = nil
    newChatKind = mode == .work ? .work : .chat
    homeVisit += 1
    if Platform.isTouchDevice { sectionTab = .home }
    route = .home
  }

  /// Shows the new-chat screen with `draft` in its composer.
  func startNewConversation(draft: String) {
    pendingDraft = draft
    startNewConversation()
  }

  /// Opens a conversation in Chat, or pushes it onto Work's own stack on
  /// touch devices so Back returns to the Work list. Sidebar and search
  /// supply the kind even for conversations outside the loaded list.
  func show(conversation id: String, project: String?, kind: ConversationKind?) {
    if kind == .work, Platform.isTouchDevice {
      sectionTab = .pinned(.work)
      mode = .work
      route = .work
      workOpenRequest = WorkOpenRequest(conversation: id, project: project)
      return
    }
    if let kind {
      sectionTab = kind == .work ? .pinned(.work) : .home
      if Platform.isTouchDevice { mode = kind == .work ? .work : .chat }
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

  /// The last selected section, used while the conversation kind is unknown.
  private(set) var sectionTab: HarmonyTab = .home

  /// The optimistic layout belongs to this replica, never to the device.
  private var pendingLayout: NavigationLayout?
  private var layout: NavigationLayout {
    pendingLayout ?? preferences.preferences?.navigationLayout ?? NavigationLayout(order: [], pins: [])
  }

  var moreOrder: [String] { MoreOrder(saved: layout.order).visible }
  var hiddenShortcuts: Set<String> { MoreOrder(saved: layout.order).hidden }
  var pinnedDestinations: [MoreDestination] {
    var seen = Set<MoreDestination>()
    return Array(layout.pins.compactMap(MoreDestination.init(rawValue:))
      .filter { $0.isVisible && seen.insert($0).inserted }.prefix(Self.maxPinnedTabs))
  }

  func reorderMore(_ order: [String], hidden: Set<String>? = nil) {
    let cards = MoreOrder(visible: order, hidden: hidden ?? hiddenShortcuts)
    let missing = layout.pins.filter { !cards.saved.contains($0) }
    saveLayout(NavigationLayout(order: cards.saved + missing, pins: layout.pins))
  }

  private func saveLayout(_ value: NavigationLayout) {
    guard value != layout else { return }
    pendingLayout = value
    Task {
      await preferences.update { $0.navigationLayout = value }
      if pendingLayout == value && (preferences.failure != nil || preferences.preferences?.navigationLayout == value) {
        pendingLayout = nil
      }
    }
  }

  func receiveLayout(_ value: NavigationLayout?) {
    if pendingLayout == value { pendingLayout = nil }
  }

  static let maxPinnedTabs = 2

  func pinnedPlugin(_ id: String) -> Plugin? {
    apps.installedPlugins.first { $0.id == id && $0.isEnabled && $0.hasUI }
  }

  private func shortcutTab(_ key: String) -> HarmonyTab? {
    if let card = MoreDestination(rawValue: key), card.isVisible { return .pinned(card) }
    guard key.hasPrefix("app/") else { return nil }
    let id = String(key.dropFirst(4))
    return pinnedPlugin(id) == nil ? nil : .plugin(id)
  }

  var visibleTabs: [HarmonyTab] {
    [.home, .bot] + layout.pins.compactMap(shortcutTab) + [.more]
  }

  func isPinned(_ destination: MoreDestination) -> Bool { shortcutPinned(destination.rawValue) }
  func pin(_ destination: MoreDestination) { setPinned(true, key: destination.rawValue) }
  func unpin(_ destination: MoreDestination) { setPinned(false, key: destination.rawValue) }

  func shortcutPinned(_ key: String) -> Bool { layout.pins.contains(key) }

  func setPinned(_ pinned: Bool, key: String) {
    guard shortcutPinned(key) != pinned, let tab = shortcutTab(key) else { return }
    var next = layout.pins.filter { $0 != key }
    if pinned {
      while next.count >= Self.maxPinnedTabs {
        if let removed = shortcutTab(next.removeFirst()) { tabRoutes.removeValue(forKey: removed) }
      }
      next.append(key)
    } else {
      tabRoutes.removeValue(forKey: tab)
    }
    var order = moreOrder
    for card in MoreDestination.ordered("") where !order.contains(card.rawValue) { order.append(card.rawValue) }
    for id in next where !order.contains(id) { order.append(id) }
    let cards = MoreOrder(visible: order, hidden: hiddenShortcuts)
    saveLayout(NavigationLayout(order: cards.saved, pins: next))
  }

  /// The tab that owns the current route. Secondary pages stay reachable
  /// through the sidebar, with the related primary destination selected.
  var selectedTab: HarmonyTab {
    let workTab: HarmonyTab = isPinned(.work) ? .pinned(.work) : .more
    switch route {
    case .plugin(let id): return visibleTabs.contains(.plugin(id)) ? .plugin(id) : .more
    case .overview: return .home
    case .bot: return .bot
    case .more: return .more
    case .work, .projects, .library, .apps, .images, .paper, .memory, .customize:
      if let card = pinnedDestinations.first(where: { $0.route == route }) { return .pinned(card) }
      return .more
    case .home: return Platform.isTouchDevice || newChatKind != .work ? .home : workTab
    case .conversation(let id, _):
      let record =
        list.conversations.first { $0.conversation == id }
        ?? (temporaryConversation?.conversation == id ? temporaryConversation : nil)
      guard let record else { return sectionTab == .pinned(.work) ? workTab : .home }
      return record.kind == .work ? workTab : .home
    case nil:
      if !visibleTabs.contains(sectionTab) { return .more }
      return sectionTab
    }
  }

  /// Returns a tab's live route, last route, or root, in that order.
  func route(for tab: HarmonyTab) -> AppRoute {
    if tab == selectedTab, let route { return route }
    if tab == .more { return .more }
    return tabRoutes[tab] ?? tab.root
  }

  /// Restores a switched tab's place. Reselecting a tab takes it to its
  /// root, keeping the draft when the new-chat screen is already there.
  func select(_ tab: HarmonyTab) {
    let last = tab == selectedTab ? nil : tabRoutes[tab]
    sectionTab = tab
    switch tab {
    case .home: mode = .chat
    case .pinned(.work): mode = .work
    case .bot, .more, .pinned, .plugin: break
    }
    if tab == .more {
      route = .more
    } else {
      route = last ?? tab.root
    }
  }
}
