import HarmonyCore
import Logging
import Observation

/// The conversation list the sidebar binds to: the projects, and the
/// conversations split into pinned, recent and archived.
///
/// Run it from the view's task; it keeps the subscriptions until cancelled.
///
/// ```swift
/// .task { await list.run() }
/// ```
@MainActor
@Observable
public final class ConversationListModel {
  /// Loaded conversation titles (not the entire server history), newest first.
  public private(set) var conversations: [ConversationRecord] = []
  /// The projects, most recently updated first.
  public private(set) var projects: [ProjectRecord] = []
  /// Whether the server has confirmed ``conversations``; false is "not synced
  /// yet" (or offline), not "no conversations".
  public private(set) var isSynced = false
  /// The last failure of a subscription or action; clear it with ``dismissFailure()``.
  public private(set) var failure: (any Error)?

  /// Whether older navigation entries can be requested.
  public private(set) var hasMoreConversations = false
  /// True while an older page is being requested.
  public private(set) var isLoadingMore = false

  private var pages: [String: ConversationPage] = [:]
  private var recordFirstPage: (@MainActor (ConversationPage) throws -> Void)?

  /// Publish only confirmed first pages. A device's pending mutations
  /// and partial offline snapshots never replace the shared index.
  public func recordConfirmedPage(_ save: @escaping @MainActor (ConversationPage) throws -> Void) {
    recordFirstPage = save
  }

  // Keep the private window separate. A missing row on the next import
  // retracts only that seed, never a row or cursor held by the replica.
  private var privatePage: ConversationPage?
  private var privateOwner: String?

  /// Replace the selected account's unconfirmed titles, including deletions.
  public func seedSidebar(_ rows: [ConversationRecord], owner: String) async {
    guard !isSynced, rows.count <= 100, privateOwner == nil || privateOwner == owner,
          pages[""]?.conversations.allSatisfy({ $0.owner == owner }) != false,
          rows.allSatisfy({ $0.owner == owner && $0.isListed }),
          Set(rows.map(\.conversation)).count == rows.count else { return }
    privateOwner = owner
    let previous = Dictionary(uniqueKeysWithValues: (privatePage?.conversations ?? []).map { ($0.conversation, $0) })
    let latest = rows.map { row in
      if let known = previous[row.conversation], known.updated >= row.updated { return known }
      return row
    }
    guard privatePage?.conversations != latest else { return }
    privatePage = ConversationPage(conversations: latest, next: nil)
    await rebuildConversations()
  }
  private var pageOrder: [String] = []
  private var requested = Set<String>()
  private let pageRequests: AsyncStream<String>
  private let pageContinuation: AsyncStream<String>.Continuation
  private var followed: [String: ConversationRecord] = [:]
  /// Counts rebuilds, so a rebuild that finishes after a newer one is dropped.
  private var generation = 0
  /// How many of the most recent conversations keep their messages
  /// subscribed while the list runs, so opening one shows it at once and
  /// synced (docs/DATA.md, Conversation subscriptions).
  public static let warmConversationCount = 6
  /// The most recent conversations' ids, each time they change; the warm
  /// subscriptions follow them.
  private let recentIDs: AsyncStream<[String]>
  private let recentIDsContinuation: AsyncStream<[String]>.Continuation
  private var lastRecentIDs: [String] = []
  /// The conversations rows on screen hold ready, each with how many rows
  /// hold it (``hold(_:)``).
  private var held: [String: Int] = [:]
  /// The newest messages a warm conversation keeps in memory: enough to
  /// fill the screen when it opens; the chat loads the rest itself.
  public nonisolated static let warmPageSize = 12
  /// Ends a warm subscription, by conversation id.
  private var warmStops: [String: AsyncStream<Void>.Continuation] = [:]
  private let connection: HarmonyConnection
  private let files: FileTransfer?
  private let minter: Minter
  private static let logger = Logger(label: "harmony.conversations")

  /// - Parameter files: Where archived conversations are read from, to keep
  ///   those warm too.
  public init(connection: HarmonyConnection, files: FileTransfer? = nil, minter: Minter = .system) {
    self.connection = connection
    self.files = files
    self.minter = minter
    (pageRequests, pageContinuation) = AsyncStream.makeStream(of: String.self)
    (recentIDs, recentIDsContinuation) = AsyncStream.makeStream(of: [String].self, bufferingPolicy: .bufferingNewest(1))
  }

  /// Primes the sidebar from the selected account's bounded local index
  /// before the shell is presented. Only a live result can confirm it.
  public func loadLocalPage(owner: String) async {
    guard pages.isEmpty else { return }
    do {
      guard let page = try await connection.conversationPage().localValue(),
            page.conversations.allSatisfy({ $0.owner == owner }), pages.isEmpty else { return }
      pages[""] = page
      pageOrder = [""]
      await rebuildConversations()
    } catch {
      Self.logger.warning("Could not load local chat list", metadata: ["error": "\(error)"])
    }
  }

  /// The conversations in no project, in sections.
  public var sections: ConversationSections {
    ConversationSections(conversations.filter { $0.project == nil })
  }

  /// `project`'s conversations in sections.
  public func sections(in project: String) -> ConversationSections {
    ConversationSections(conversations.filter { $0.project == project })
  }

  /// The project named `id`, if the account has it.
  public func project(_ id: String) -> ProjectRecord? {
    projects.first { $0.project == id }
  }

  /// How many conversations, in a project or not, have an unread reply.
  public var unreadCount: Int {
    ConversationSections(conversations).unread.count
  }

  /// Subscribes to the conversations and the projects until the calling
  /// task is cancelled.
  public func run() async {
    do {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await self.watchConversations() }
        group.addTask { await self.watchFollowedConversations() }
        group.addTask { try await self.watchProjects() }
        group.addTask { await self.keepRecentMessagesWarm() }
        try await group.waitForAll()
      }
    } catch {
      Self.logger.error("conversation list failed", metadata: ["error": "\(error)"])
      failure = error
    }
  }

  /// Requests the next older 50 titles. Calls while a page is loading do
  /// nothing, so a scrolling view cannot accidentally queue the whole account.
  public func loadMoreConversations() {
    guard hasMoreConversations, !isLoadingMore,
          let last = pageOrder.last, let cursor = pages[last]?.next,
          requested.insert(cursor).inserted else { return }
    isLoadingMore = true
    pageContinuation.yield(cursor)
  }

  private func watchConversations() async throws {
    // A discarding group rethrows the first page's failure, so the caller reconnects.
    try await withThrowingDiscardingTaskGroup { group in
      group.addTask { try await self.watchPage(after: nil) }
      for await cursor in pageRequests {
        group.addTask { try await self.watchPage(after: cursor) }
      }
      group.cancelAll()
    }
  }

  // A local replica may know only the open chat during reconnection.
  // Only a confirmed page can remove titles or move a confirmed cursor.
  static func reconciled(previous: ConversationPage?, incoming: ConversationPage, synced: Bool) -> ConversationPage {
    guard !synced, let previous, let owner = previous.conversations.first?.owner,
          previous.conversations.allSatisfy({ $0.owner == owner }),
          incoming.conversations.allSatisfy({ $0.owner == owner }) else { return incoming }
    guard !incoming.conversations.isEmpty else { return previous }
    var rows = Dictionary(previous.conversations.map { ($0.conversation, $0) }, uniquingKeysWith: { first, _ in first })
    for row in incoming.conversations {
      if let known = rows[row.conversation], known.updated >= row.updated { continue }
      rows[row.conversation] = row
    }
    let ordered = rows.values.sorted {
      $0.updated == $1.updated ? $0.conversation < $1.conversation : $0.updated > $1.updated
    }
    var retained = Array(ordered.prefix(50))
    if ordered.count > 50 {
      let ids = Set(retained.map(\.conversation))
      let pins = ConversationSections(ordered).pinned.prefix(50)
      retained.append(contentsOf: pins.filter { !ids.contains($0.conversation) })
    }
    return ConversationPage(conversations: retained, next: previous.next ?? incoming.next)
  }

  private let liveConversations = LiveSnapshots()
  private let liveProjects = LiveSnapshots()
  private func watchPage(after cursor: String?) async throws {
    let key = cursor ?? ""
    for try await snapshot in connection.conversationPage(after: cursor) {
      pages[key] = Self.reconciled(previous: pages[key], incoming: snapshot.value, synced: snapshot.isSynced)
      Self.logger.debug("conversation page", metadata: [
        "after": "\(cursor ?? "-")", "rows": "\(snapshot.value.conversations.count)", "synced": "\(snapshot.isSynced)",
      ])
      if !pageOrder.contains(key) { pageOrder.append(key) }
      if cursor == nil {
        isSynced = snapshot.isSynced
        if isSynced { privatePage = nil }
      }
      if cursor == nil, snapshot.isSynced, let recordFirstPage {
        do {
          try recordFirstPage(snapshot.value)
        } catch {
          Self.logger.error("Could not save the confirmed sidebar", metadata: ["cause": "\(type(of: error))"])
          failure = error
        }
      }
      // Rows the replica already holds show at once; a page it has none of
      // waits for the server.
      if cursor != nil, snapshot.isSynced || !snapshot.value.conversations.isEmpty { isLoadingMore = false }
      hasMoreConversations = isSynced && pageOrder.last.flatMap { pages[$0]?.next } != nil
      await rebuildConversations()
    }
  }

  private func watchFollowedConversations() async {
    var watches: [String: Task<Void, Never>] = [:]
    for await ids in await connection.trackedConversations() {
      guard !Task.isCancelled else { break }
      let wanted = Set(ids)
      // Join evictions before admitting replacements. An old subscription
      // must never publish over a later visit to the same conversation.
      let expired = watches.keys.filter { !wanted.contains($0) }
      for id in expired { watches[id]?.cancel() }
      for id in expired { await watches.removeValue(forKey: id)?.value }
      guard !Task.isCancelled else { break }
      let previousCount = followed.count
      followed = followed.filter { wanted.contains($0.key) }
      for id in ids where watches[id] == nil {
        watches[id] = Task {
          do {
            try await watchFollowedConversation(id)
          } catch is CancellationError {
            Self.logger.debug("Stopped following conversation", metadata: ["conversation": "\(id)"])
          } catch {
            Self.logger.error("Could not follow conversation", metadata: ["conversation": "\(id)", "error": "\(error)"])
            failure = error
          }
        }
      }
      if previousCount != followed.count { await rebuildConversations() }
    }
    for watch in watches.values { watch.cancel() }
    for watch in watches.values { await watch.value }
  }

  /// Keeps a tracked conversation's row current. Its messages are
  /// subscribed only while its screen is open (docs/DATA.md).
  private func watchFollowedConversation(_ id: String) async throws {
    for try await snapshot in connection.conversation(id) {
      try Task.checkCancellation()
      // A sub-agent's or a temporary chat is followed while it is open, but
      // belongs to no list.
      if let record = snapshot.value, record.isListed {
        // A row the list already shows as it is changes nothing.
        guard followed[id] != record else { continue }
        followed[id] = record
      } else if snapshot.isSynced || snapshot.value != nil {
        guard followed.removeValue(forKey: id) != nil else { continue }
      } else {
        continue
      }
      await rebuildConversations()
    }
  }

  /// Merges the pages and the followed rows away from the main actor and
  /// shows the result unless a newer rebuild started meanwhile.
  private func rebuildConversations() async {
    generation += 1
    let started = generation
    var visible = pageOrder.compactMap { pages[$0] }
    if let privatePage, !isSynced {
      if let index = pageOrder.firstIndex(of: ""), let local = pages[""] {
        visible[index] = Self.reconciled(previous: local, incoming: privatePage, synced: false)
      } else {
        visible.append(privatePage)
      }
    }
    let (merged, rows) = await Self.merge(pages: visible, followed: followed)
    guard started == generation else { return }
    liveConversations.apply(rows, isSynced: isSynced) {
      self.conversations = merged
    }
    let warm = merged.prefix(Self.warmConversationCount)
    // Imported rows are replaceable. Keep them out of the replica's warm
    // record cache so reopening a deleted chat cannot recover an old seed.
    for record in warm where privatePage == nil || privatePage?.conversations.contains(record) != true {
      connection.warmConversations.store(record)
    }
    let recent = warm.map(\.conversation)
    if recent != lastRecentIDs {
      lastRecentIDs = recent
      yieldWarm()
    }
  }

  /// Keeps `ids` warm, their newest page fetched and in memory, until as
  /// many ``release(_:)`` calls: every chat a list shows, and a few around
  /// it, so opening or scrolling to one never waits.
  public func hold(_ ids: [String]) {
    for id in ids { held[id, default: 0] += 1 }
    yieldWarm()
  }

  /// Lets go of what a ``hold(_:)`` kept warm.
  public func release(_ ids: [String]) {
    for id in ids {
      guard let count = held[id] else { continue }
      held[id] = count > 1 ? count - 1 : nil
    }
    yieldWarm()
  }

  private var constrained = false

  /// Sheds the warm subscriptions and message trees while `value` is true, for
  /// an app in the background. Visible conversations keep their own live
  /// subscriptions.
  public func setMemoryConstrained(_ value: Bool) {
    constrained = value
    if value { connection.warmConversations.removeAll() }
    yieldWarm()
  }

  /// The recent conversations and the held ones, to the warm subscriptions.
  private func yieldWarm() {
    guard !constrained else {
      recentIDsContinuation.yield([])
      return
    }
    let visible = held.keys.sorted { (held[$0] ?? 0) > (held[$1] ?? 0) }
    var ids = Array(visible.prefix(12))
    ids += lastRecentIDs.filter { held[$0] == nil }
    recentIDsContinuation.yield(ids)
  }

  /// Keeps the messages of the ``warmConversationCount`` most recent
  /// conversations subscribed: a conversation that joins them is subscribed,
  /// one that leaves them is let go (the replica keeps its rows).
  private func keepRecentMessagesWarm() async {
    await withDiscardingTaskGroup { group in
      for await ids in recentIDs {
        let wanted = Set(ids)
        for (id, stop) in warmStops where !wanted.contains(id) {
          stop.finish()
          warmStops[id] = nil
        }
        for id in ids where warmStops[id] == nil {
          let (stopped, stop) = AsyncStream.makeStream(of: Void.self)
          warmStops[id] = stop
          let connection = connection
          if let blob = conversations.first(where: { $0.conversation == id })?.coldBlob {
            guard let files else { continue }
            group.addTask { await Self.keepWarm(id, archived: blob, files: files, connection: connection, until: stopped) }
          } else {
            group.addTask { await Self.keepWarm(id, connection: connection, until: stopped) }
          }
        }
      }
      group.cancelAll()
    }
  }

  /// Holds one conversation's messages subscribed until `stopped` finishes.
  @concurrent private static func keepWarm(
    _ id: String, connection: HarmonyConnection, until stopped: AsyncStream<Void>
  ) async {
    await withDiscardingTaskGroup { group in
      group.addTask {
        do {
          // Builds each snapshot as an open chat would and keeps it, so
          // opening this conversation shows it in the first frame.
          for try await snapshot in connection.messages(in: id, latest: warmPageSize) {
            let tree = await MessageTree.building(snapshot.value)
            await connection.warmConversations.store(tree, isSynced: snapshot.isSynced, for: id)
          }
        } catch is CancellationError {
          // Let go: it left the recent conversations, or the list stopped.
          Logger(label: "harmony.conversations").debug(
            "recent conversation let go", metadata: ["conversation": "\(id)"])
        } catch {
          Logger(label: "harmony.conversations").error(
            "recent conversation subscription failed", metadata: ["conversation": "\(id)", "error": "\(error)"])
        }
      }
      for await _ in stopped {}
      group.cancelAll()
    }
  }

  /// Reads one archived conversation's snapshot ahead, so opening it shows
  /// it at once and works offline. It is kept on disk and read once; without
  /// a connection it is tried again until `stopped` finishes.
  @concurrent private static func keepWarm(
    _ id: String, archived blob: ColdBlobRef, files: FileTransfer, connection: HarmonyConnection,
    until stopped: AsyncStream<Void>
  ) async {
    await withDiscardingTaskGroup { group in
      group.addTask {
        var pause = Duration.seconds(2)
        while !Task.isCancelled {
          do {
            let snapshot = try await files.coldSnapshot(conversation: id, ref: blob)
            let tree = await MessageTree.building(snapshot.messages)
            await connection.warmConversations.store(tree, isSynced: true, coldSHA256: blob.sha256, for: id)
            return
          } catch {
            Logger(label: "harmony.conversations").notice(
              "archived conversation not read ahead", metadata: ["conversation": "\(id)", "error": "\(error)"])
          }
          do { try await Task.sleep(for: pause) } catch { return }
          pause = min(pause * 2, .seconds(60))
        }
      }
      for await _ in stopped {}
      group.cancelAll()
    }
  }

  /// What a chat's row shows, for telling whether it changed.
  nonisolated static func shownVersion(_ record: ConversationRecord) -> Int {
    var hasher = Hasher()
    hasher.combine(record.title)
    hasher.combine(record.updated)
    hasher.combine(record.pinned)
    hasher.combine(record.archived)
    hasher.combine(record.project)
    hasher.combine(record.runState.rawValue)
    hasher.combine(record.unread)
    return hasher.finalize()
  }

  /// On overlap the latest version wins. At equal dates the first page
  /// beats an older page, and a direct subscription beats both.
  @concurrent static func merge(
    pages: [ConversationPage], followed: [String: ConversationRecord]
  ) async -> ([ConversationRecord], [LiveRow]) {
    var byID: [String: ConversationRecord] = [:]
    // A Bot's thread is one persistent conversation reached from its own
    // screen, never a chat in the list, even when this device followed it
    // before Bots were kept out of following.
    for page in pages {
      for row in page.conversations where row.isListed {
        if let current = byID[row.conversation], current.updated >= row.updated { continue }
        byID[row.conversation] = row
      }
    }
    for (id, record) in followed where record.isListed {
      if let current = byID[id], current.updated > record.updated { continue }
      byID[id] = record
    }
    let records = byID.values.sorted {
      $0.updated == $1.updated ? $0.conversation < $1.conversation : $0.updated > $1.updated
    }
    return (records, records.map { LiveRow($0.conversation, shownVersion($0)) })
  }

  private func watchProjects() async throws {
    for try await snapshot in connection.projects() {
      let records = snapshot.value
      // Pinned projects first, the latest pinned on top; then the rest,
      // the latest changed first.
      let sorted = records.sorted { a, b in
        switch (a.pinned, b.pinned) {
        case let (left?, right?): left > right
        case (.some, nil): true
        case (nil, .some): false
        case (nil, nil): a.updated > b.updated
        }
      }
      liveProjects.apply(sorted.map { LiveRow($0.project, $0.updated) }, isSynced: snapshot.isSynced) {
        self.projects = sorted
      }
    }
  }

  public func dismissFailure() { failure = nil }

  // MARK: Actions

  /// Creates a project and answers its id, or `nil` when it was refused.
  @discardableResult
  public func createProject(title: String, description: String? = nil) async -> String? {
    let id = minter.id()
    let save = ProjectSave(project: id, title: title, description: description, at: minter.now())
    do {
      try await connection.saveProject(save)
      return id
    } catch is CancellationError {
      return nil
    } catch {
      failure = error
      return nil
    }
  }

  /// Renames `project`, changes its description, or archives or restores it.
  public func update(_ project: ProjectRecord, _ edit: (inout ProjectSave) -> Void) async {
    var save = ProjectSave(
      project: project.project, title: project.title, description: project.description,
      archived: project.archived != nil, pinned: project.pinned != nil, at: minter.now())
    edit(&save)
    await attempt { try await connection.saveProject(save) }
  }

  /// Pins `project` to the top of the Projects list, or unpins it.
  public func setPinned(_ pinned: Bool, _ project: ProjectRecord) async {
    await update(project) { $0.pinned = pinned }
  }

  /// Deletes `project`; its conversations, artifacts and pages stay, in no project.
  public func delete(_ project: ProjectRecord) async {
    await attempt { try await connection.deleteProject(ProjectTarget(project: project.project)) }
  }

  /// Pins or unpins `conversation`.
  public func setPinned(_ pinned: Bool, _ conversation: ConversationRecord) async {
    await change(conversation) { $0.pinned = pinned }
  }

  /// Archives or restores `conversation`.
  public func setArchived(_ archived: Bool, _ conversation: ConversationRecord) async {
    await change(conversation) { $0.archived = archived }
  }

  /// Asks the worker to name `conversation` again from its current branch;
  /// the new title arrives with its row.
  public func regenerateTitle(_ conversation: ConversationRecord) async {
    do {
      try await connection.retitle(
        RetitleConversation(command: minter.id(), conversation: conversation.conversation, at: minter.now()))
    } catch {
      Self.logger.error(
        "title request failed", metadata: ["conversation": "\(conversation.conversation)", "error": "\(error)"])
      failure = error
    }
  }

  /// Renames `conversation`.
  public func rename(_ conversation: ConversationRecord, to title: String) async {
    await change(conversation) { $0.title = title }
  }

  /// Moves `conversation` into `project`, or out of any project for `nil`.
  public func move(_ conversation: ConversationRecord, to project: String?) async {
    await change(conversation) { $0.project = project ?? "" }
  }

  /// Deletes `conversation` and its messages.
  public func delete(_ conversation: ConversationRecord) async {
    await attempt {
      try await connection.deleteConversation(ConversationTarget(conversation: conversation.conversation, at: minter.now()))
    }
  }

  /// Clears `conversation`'s unread mark.
  public func markRead(_ conversation: ConversationRecord) async {
    await attempt {
      try await connection.markConversationRead(ConversationTarget(conversation: conversation.conversation, at: minter.now()))
    }
  }

  private func change(_ conversation: ConversationRecord, _ edit: (inout ConversationSave) -> Void) async {
    var save = ConversationSave(conversation: conversation.conversation, at: minter.now())
    edit(&save)
    await attempt { try await connection.saveConversation(save) }
  }

  private func attempt(_ action: () async throws -> some Any) async {
    do { _ = try await action() } catch is CancellationError { return } catch { failure = error }
  }
}
