import Foundation
import HarmonyCore
import Logging
import Observation

/// One open conversation: the visible branch of its messages (streaming
/// replies included) and the actions of the composer and message menus.
///
/// A conversation that does not exist yet becomes real with its first
/// ``send(_:attachments:replyingTo:)``, which creates it in `project` (or in no project).
///
/// ```swift
/// .task { await conversation.run() }
/// ```
@MainActor
@Observable
public final class ConversationModel {
  /// The conversation's id.
  public let id: String
  /// The project a new conversation is created in, or nil for none.
  public let project: String?
  /// The model chosen here that the conversation's row does not show yet;
  /// `nil` keeps the conversation's own. It clears once the row carries it,
  /// so a choice made on another device shows here too.
  public var modelRoute: ModelRoute?
  /// The thinking level chosen here, pending like ``modelRoute``.
  public var thinking: String?
  /// The kind the conversation is created with by its first message.
  public var newKind: ConversationKind = .chat
  /// The Work folder's path a new conversation works in, chat or Work;
  /// nil when its computer has none (docs/DATA.md, Where a conversation
  /// works).
  public var newFolder: String?
  /// The computer a new conversation works on: a tunnel device id, or nil
  /// for Cloud.
  public var newDevice: String?
  /// Set to start the new conversation as a temporary one.
  public var newTemporary: TemporaryChat?
  /// The experimental bash-mode choice for a conversation that does not exist
  /// yet; it is applied by its first message (docs/BASH_MODE.md).
  public var newBashMode = false

  /// The conversation's row; `nil` until it exists.
  public private(set) var conversation: ConversationRecord?
  /// The messages of the branch on screen, oldest first.
  public private(set) var messages: [ChatMessage] = []
  /// Whether the server has confirmed ``messages``; an empty conversation
  /// that is not synced may still be loading.
  public private(set) var isSynced = false
  /// The last failure of a subscription or action; clear it with ``dismissFailure()``.
  public private(set) var failure: (any Error)?
  /// Whether the person asked the running reply to stop and it has not
  /// stopped yet: shown at once, before the server has answered.
  public private(set) var isStopping = false

  /// A message on its way, drawn from the moment it is sent: saving it on
  /// this device can take a second, and the person must not wait for that.
  /// The stored message has the same id and takes its place.
  private var outgoing: (record: MessageRecord, accepted: Bool)?
  /// The composer's last request, which goes on when its screen closes.
  @ObservationIgnored private var delivery: (id: UUID, work: Task<Bool, Never>)?

  @ObservationIgnored private var tree = MessageTree([])
  @ObservationIgnored private var includesHiddenEvents = false
  private var coldTree: MessageTree?
  private var loadedColdSHA256: String?
  /// Model choices waiting to be saved on the conversation, in order.
  private let modelChoices: AsyncStream<ConversationSave>
  private let modelChoiceSink: AsyncStream<ConversationSave>.Continuation
  private static let logger = Logger(label: "harmony.conversation")
  private let connection: HarmonyConnection
  private let files: FileTransfer?
  private let minter: Minter

  /// Creates the model of conversation `id`.
  public init(
    id: String,
    project: String? = nil,
    connection: HarmonyConnection,
    files: FileTransfer? = nil,
    minter: Minter = .system
  ) {
    self.id = id
    self.project = project
    self.connection = connection
    self.files = files
    self.minter = minter
    (modelChoices, modelChoiceSink) = AsyncStream.makeStream(of: ConversationSave.self, bufferingPolicy: .unbounded)
    // A warm conversation shows at once; the subscription takes over when
    // its first snapshot arrives.
    if let warm = connection.warmConversations.entry(id) {
      conversation = warm.record
      if let tree = warm.tree {
        self.tree = tree
        isSynced = warm.isSynced
        if let blob = warm.record?.coldBlob, warm.coldSHA256 == blob.sha256 {
          coldTree = tree
          loadedColdSHA256 = blob.sha256
        }
      }
      rebuild()
    }
  }

  /// Whether experimental bash mode is on: the conversation's durable state,
  /// or the pending choice before its first message creates it.
  public var bashMode: Bool {
    conversation.map { $0.bashMode == true } ?? newBashMode
  }

  /// Turns experimental bash mode on or off for this conversation only. An
  /// existing conversation saves the choice; a new one keeps it until its
  /// first message creates the row.
  public func chooseBashMode(_ on: Bool) {
    guard conversation != nil else {
      newBashMode = on
      return
    }
    modelChoiceSink.yield(ConversationSave(conversation: id, bashMode: on, at: minter.now()))
  }

  /// Answers with `route` at `thinking` from now on. A conversation that
  /// exists keeps the choice in its row, so every device and the next launch
  /// show it; a new one gets it with its first message.
  public func choose(_ route: ModelRoute?, thinking: String?) {
    modelRoute = route
    self.thinking = thinking
    guard conversation != nil, let route else { return }
    modelChoiceSink.yield(ConversationSave(conversation: id, modelRoute: route, thinking: thinking ?? "", at: minter.now()))
  }

  /// The branch to draw: ``messages``, and while a sent message waits for its
  /// reply, a reply that has not started yet.
  ///
  /// Sending queues the reply on the replica at once, before the server has
  /// answered, so the reply shows and animates the moment the message is sent;
  /// the worker's reply takes its place when it starts. A send the server
  /// refuses is undone on the replica, and the waiting reply goes with it.
  public var shownMessages: [ChatMessage] {
    let waiting = waitingMessages
    let visible = branchWithWaitingReply
    let branch = includesHiddenEvents ? visible.filter { !$0.showsNothing } : visible
    guard let conversation, !waiting.isEmpty else { return branch }
    // Messages sent into the running reply show after it until it reads
    // them (docs/DATA.md, Steering).
    let pending = MessageRecord(
      owner: conversation.owner, conversation: id, message: Self.waitingMessagesID, parent: messages.last?.id,
      role: .system, text: "", parts: waiting.map(MessagePart.init(event:)), state: .sent,
      created: waiting[0].at, updated: waiting[waiting.count - 1].at)
    return branch
      + [ChatMessage(record: pending, position: BranchPosition(versions: [pending.message], index: 0))]
  }

  /// The id of the row holding ``waitingMessages`` in ``shownMessages``.
  public static let waitingMessagesID = "waiting-messages"

  /// ``messages``, and the reply that has not started yet.
  private var branchWithWaitingReply: [ChatMessage] {
    // A `system` message (events, docs/DATA.md, Conversation events) is
    // answered like the person's.
    guard let last = messages.last, last.role != .assistant,
      last.id == outgoing?.record.message || (conversation?.runState ?? .idle) != .idle
    else { return messages }
    let waiting = MessageRecord(
      owner: last.record.owner, conversation: id, message: "\(last.id):reply", parent: last.id,
      role: .assistant, text: "", state: .streaming,
      created: last.record.created, updated: last.record.updated
    )
    return messages + [ChatMessage(record: waiting, position: BranchPosition(versions: [waiting.message], index: 0))]
  }

  /// Whether a message is on its way to the server.
  public var isSending: Bool { outgoing != nil }

  /// Whether a reply is queued, running or still streaming.
  public var isReplying: Bool {
    outgoing != nil || (conversation?.runState ?? .idle) != .idle || messages.last?.isStreaming == true
  }

  /// Subscribes to the conversation and its messages until the calling task
  /// is cancelled. Opening a conversation clears its unread mark.
  public func run() async {
    let history = connection.warmConversations.replyStore
    let observer = history?.observe(id) { [weak self] change in
      guard let self else { return }
      if !isSynced { loadPrivateReplies() }
      else if case .enteredRecentChats = change { savePrivateReplies() }
    }
    defer { if let observer { history?.stopObserving(observer) } }
    if history != nil { loadPrivateReplies() }
    // The server's answer to clearing the mark can take long, and the
    // conversation must keep showing changes meanwhile.
    let (unreadMarks, unreadMarkSink) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    do {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await self.watchMessages() }
        group.addTask { try await self.watchConversation(unreadMarks: unreadMarkSink) }
        group.addTask { await self.saveModelChoices() }
        group.addTask { for await _ in unreadMarks { await self.markRead() } }
        try await group.waitForAll()
      }
    } catch {
      Self.logger.error("conversation failed", metadata: ["conversation": "\(id)", "error": "\(error)"])
      failure = error
    }
  }

  /// Drops the pending choice the row now carries.
  private func settleModelChoice() {
    guard let record = conversation else { return }
    if let route = modelRoute, route.v2 == record.modelRoute?.v2 { modelRoute = nil }
    if let level = thinking, (level.isEmpty ? nil : level) == record.thinking, modelRoute == nil { thinking = nil }
  }

  private func saveModelChoices() async {
    for await save in modelChoices {
      do { try await connection.saveConversation(save) } catch is CancellationError { return } catch { record(error) }
    }
  }

  /// Capture only the inputs that select a branch. Metadata changes during
  /// preparation (e.g. a new title) do not invalidate the projection.
  private struct Branch: Equatable, Sendable {
    let leaf: String?
    let running: Bool

    func messages(in tree: MessageTree) -> [ChatMessage] {
      tree.visible(activeLeaf: leaf, skipTrailingFailed: running)
    }
  }

  private var branch: Branch {
    Branch(leaf: conversation?.activeLeaf, running: (conversation?.runState ?? .idle) != .idle)
  }

  /// Prepare the tree, message path and animation fingerprints in the same
  /// background pass. A streamed word doesn't change a row's animation.
  @concurrent private static func prepare(_ records: [MessageRecord], for branch: Branch) async
    -> (tree: MessageTree, messages: [ChatMessage], rows: [LiveRow]) {
    let tree = MessageTree(records)
    let rows = records.map { message in
      var version = Hasher()
      version.combine(message.state.rawValue)
      version.combine(message.failure)
      version.combine(message.attachments.count)
      for part in message.parts {
        version.combine(part.call)
        version.combine(part.state.rawValue)
        version.combine(part.output != nil)
      }
      return LiveRow(message.message, version.finalize())
    }
    return (tree, branch.messages(in: tree), rows)
  }

  private let liveMessages = LiveSnapshots()
  @ObservationIgnored private var confirmedConversation: ConversationRecord?
  @ObservationIgnored private var confirmedMessages: [MessageRecord]?
  @ObservationIgnored private var seededReplies = false
  @ObservationIgnored private var confirmedAbsent = false

  private func loadPrivateReplies() {
    guard let history = connection.warmConversations.replyStore, !isSynced,
          confirmedMessages == nil, !confirmedAbsent, conversation?.isCold != true,
          conversation.map({ $0.isListed && $0.owner == history.owner }) ?? true,
          outgoing == nil, newTemporary == nil,
          messages.isEmpty || seededReplies else { return }
    do {
      let records = try history.replies(in: id)
      guard records.count <= ConversationListModel.warmPageSize,
            records.allSatisfy({ $0.owner == history.owner && $0.conversation == id && $0.state == .sent }),
            seededReplies || !records.isEmpty else { return }
      tree = MessageTree(records)
      seededReplies = true
      rebuild()
    } catch {
      Self.logger.error("Could not read the private reply window", metadata: ["cause": "\(type(of: error))"])
      failure = error
    }
  }

  private func savePrivateReplies() {
    guard let history = connection.warmConversations.replyStore,
          let record = confirmedConversation, record.owner == history.owner,
          record.isListed, !record.isCold, record.runState == .idle,
          let confirmedMessages, confirmedMessages.allSatisfy({
            $0.owner == record.owner && $0.conversation == record.conversation && $0.state != .streaming
          }) else { return }
    do {
      try history.record(confirmedMessages, in: record)
    } catch {
      Self.logger.error("Could not store the private reply window", metadata: ["cause": "\(type(of: error))"])
      failure = error
    }
  }

  private func watchMessages() async throws {
    for try await snapshot in connection.messages(in: id) {
      if connection.warmConversations.replyStore != nil {
        if seededReplies && !snapshot.isSynced && snapshot.value.isEmpty { continue }
        seededReplies = false
        confirmedMessages = snapshot.isSynced ? Array(snapshot.value.suffix(ConversationListModel.warmPageSize)) : nil
        savePrivateReplies()
      }
      if conversation?.isCold == true, snapshot.value.isEmpty {
        // An archived conversation has no rows; its messages are in the
        // snapshot, which may still be on its way.
        if let coldTree {
          tree = coldTree
          isSynced = true
          rebuild()
        }
        continue
      }
      let selected = branch
      let prepared = await Self.prepare(snapshot.value, for: selected)
      try Task.checkCancellation()
      connection.warmConversations.store(prepared.tree, isSynced: snapshot.isSynced, for: id)
      liveMessages.apply(prepared.rows, isSynced: snapshot.isSynced) {
        self.isSynced = snapshot.isSynced
        self.tree = prepared.tree
        self.rebuild(prepared: selected == self.branch ? prepared.messages : nil)
      }
      Self.logger.debug("messages", metadata: [
        "conversation": "\(id)", "rows": "\(snapshot.value.count)", "shown": "\(messages.count)",
        "synced": "\(snapshot.isSynced)", "leaf": "\(conversation?.activeLeaf ?? "-")",
      ])
    }
  }

  private func watchConversation(unreadMarks: AsyncStream<Void>.Continuation) async throws {
    var tracked = false
    for try await snapshot in connection.conversation(id) {
      try Task.checkCancellation()
      let record = snapshot.value
      if let history = connection.warmConversations.replyStore {
        confirmedConversation = snapshot.isSynced ? record : nil
        if snapshot.isSynced {
          confirmedAbsent = record == nil
        }
        if seededReplies, confirmedAbsent || record.map({ !$0.isListed || $0.isCold || $0.owner != history.owner }) == true {
          seededReplies = false
          tree = MessageTree([])
          rebuild()
        }
        savePrivateReplies()
      }
      // A blank composer has an id but no row. Only a listed chat belongs
      // in the sidebar's persistent window, once per visit.
      if !tracked, record?.isListed == true {
        try await connection.trackConversation(id)
        tracked = true
      }
      Self.logger.debug("conversation", metadata: [
        "conversation": "\(id)", "found": "\(record != nil)", "run": "\(record.map { "\($0.runState)" } ?? "-")",
      ])
      let previousBranch = branch
      conversation = record
      if let record { connection.warmConversations.store(record) }
      if let coldBlob = record?.coldBlob {
        if loadedColdSHA256 != coldBlob.sha256 {
          // No rows is not "no messages" until the snapshot is here.
          if messages.isEmpty { isSynced = false }
          await loadColdSnapshot(coldBlob)
        }
      } else {
        coldTree = nil
        loadedColdSHA256 = nil
      }
      settleModelChoice()
      if branch != previousBranch || outgoing != nil || isStopping { rebuild() }
      if conversation?.unread == true { unreadMarks.yield() }
    }
  }

  /// Loads an archived conversation's immutable cold snapshot for read-only
  /// viewing without hydrating KwiftDB or resetting its inactivity timer.
  private func loadColdSnapshot(_ ref: ColdBlobRef) async {
    guard let files else { return }
    do {
      let snapshot = try await files.coldSnapshot(conversation: id, ref: ref)
      let built = await MessageTree.building(snapshot.messages)
      loadedColdSHA256 = ref.sha256
      coldTree = built
      tree = built
      isSynced = true
      connection.warmConversations.store(built, isSynced: true, coldSHA256: ref.sha256, for: id)
      rebuild()
    } catch {
      Self.logger.error("cold snapshot load failed", metadata: ["conversation": "\(id)", "error": "\(error)"])
      record(error)
    }
  }

  /// Whether this conversation currently lives in read-only cold blob storage.
  public var isCold: Bool { conversation?.isCold == true }

  /// Hydrates a cold conversation back into KwiftDB before an interactive write.
  private func hydrateIfCold() async throws {
    guard conversation?.isCold == true, let files else { return }
    try await files.hydrateConversation(id)
  }

  private func rebuild(prepared: [ChatMessage]? = nil) {
    includesHiddenEvents = tree.includesHiddenEvents
    messages = prepared ?? branch.messages(in: tree)
    showOutgoing()
    if isStopping, !isReplying { isStopping = false }
  }

  /// Draws ``outgoing`` after the message it follows until the stored one
  /// shows with its reply queued, so nothing blinks as one takes over.
  private func showOutgoing() {
    guard let outgoing else { return }
    let id = outgoing.record.message
    let isShown = messages.contains { $0.id == id }
    let isQueued = (conversation?.runState ?? .idle) != .idle
    if isShown ? isQueued || outgoing.accepted : outgoing.accepted && tree.contains(id) {
      self.outgoing = nil
      return
    }
    guard !isShown else { return }
    // An edit follows an earlier message: what came after it is replaced.
    let kept = messages.firstIndex { $0.id == outgoing.record.parent }.map { messages[...$0] } ?? []
    let versions = tree.versions(after: outgoing.record.parent).filter { $0 != id } + [id]
    messages = kept + [
      ChatMessage(record: outgoing.record, position: BranchPosition(versions: versions, index: versions.count - 1))
    ]
  }

  public func dismissFailure() { failure = nil }

  /// Why the last reply failed, as the conversation stores it: every device
  /// shows it in the composer until it is dismissed or a message is sent.
  public var replyFailure: String? {
    guard !isReplying else { return nil }
    return conversation?.failure
  }

  /// Set when a provider's safeguards stopped the last reply.
  public var safeguardStop: SafeguardStop? {
    guard !isReplying else { return nil }
    return conversation?.safeguardStop
  }

  /// The message whose reply failed, taken out of the conversation: every
  /// device can retry it independently of the current draft.
  public var unsent: UnsentMessage? {
    guard !isReplying else { return nil }
    return conversation?.unsent
  }

  /// Clears ``replyFailure`` and ``unsent`` on every device; the replica
  /// clears them at once.
  public func dismissReplyFailure() async {
    do {
      try await connection.dismissConversationFailure(ConversationTarget(conversation: id, at: minter.now()))
    } catch {
      record(error)
    }
  }

  /// Goes on from a failed reply that stayed. One that left nothing has its
  /// turn sent again with its own attachments and quote, or, when that
  /// message remains in history, answered again.
  @discardableResult
  public func retryFailedReply(using route: ModelRoute? = nil, thinking level: String? = nil) async -> Bool {
    guard !isReplying, replyFailure != nil else { return false }
    let selected = route ?? modelRoute ?? conversation?.modelRoute
    let effort = route == nil ? (thinking ?? conversation?.thinking) : (level ?? "")
    if let unsent {
      var request = SendMessage(
        command: minter.id(), conversation: id, message: minter.id(),
        parent: messages.last?.id ?? conversation?.activeLeaf, text: unsent.text, attachments: unsent.attachments,
        replyTo: unsent.replyTo, modelRoute: selected, thinking: effort, at: minter.now())
      request.restoringUnsent = true
      return await submit(request)
    }
    let last = messages.last { message in
      message.role == .user || message.record.state == .failed || message.record.parts.contains { $0.event != nil }
    }
    guard let last else { return false }
    return await retry(last.id, using: selected, thinking: effort)
  }

  // MARK: Actions

  /// Runs `work` once for `id` and answers whether the server took it.
  ///
  /// A screen that closes while its message is on the way asks again when it
  /// comes back: it then waits for the same request instead of sending the
  /// message a second time.
  public func deliver(_ id: UUID, _ work: @escaping @MainActor () async -> Bool) async -> Bool {
    if let delivery, delivery.id == id { return await delivery.work.value }
    let task = Task { await work() }
    delivery = (id, task)
    return await task.value
  }

  /// Appends a turn to the active branch. `replyingTo` quotes a message without branching.
  ///
  /// Suspends until the server accepts the request (see
  /// ``HarmonyConnection/send(_:)``); the message shows at once.
  ///
  /// - Returns: Whether the request was accepted.
  @discardableResult
  public func send(_ text: String, attachments: [AttachmentRecord] = [], replyingTo: String? = nil) async -> Bool {
    await send(text, after: messages.last?.id, attachments: attachments, replyingTo: replyingTo)
  }

  /// Sends `text` and `attachments` as an edited version of `message`: a
  /// sibling that follows `message`'s parent. The conversation then shows the
  /// new branch.
  @discardableResult
  public func edit(_ message: ChatMessage, to text: String, attachments: [AttachmentRecord]) async -> Bool {
    await send(text, after: message.record.parent, attachments: attachments, replyingTo: message.record.quote?.message)
  }

  /// Answers again the user message `message` is, or answers: a reply that
  /// failed or disappointed is retried by retrying the message before it.
  @discardableResult
  public func retry(_ message: ChatMessage) async -> Bool {
    guard let answered = message.role == .user ? message.id : message.record.parent else { return false }
    return await retry(answered, using: modelRoute, thinking: thinking)
  }

  /// Asks for a reply to `answered`: a message, or a failed reply to go on from.
  private func retry(_ answered: String, using route: ModelRoute?, thinking level: String?) async -> Bool {
    return await submit(SendMessage(
      command: minter.id(), conversation: id, newConversation: newConversation(titled: ""),
      message: nil, parent: nil, text: "", retry: answered,
      modelRoute: route, thinking: level, at: minter.now()
    ))
  }

  /// The messages sent into the running reply that it has not read yet,
  /// oldest first: shown after it, as the person's, until its next step
  /// takes them (docs/DATA.md, Steering).
  public var waitingMessages: [ConversationEvent] {
    guard isReplying else { return [] }
    return (conversation?.events ?? []).filter { $0.kind == .message }
  }

  /// Sends `text` into the running reply (docs/DATA.md, Steering): with
  /// `interrupts` (the default) it goes in at once and the tool the reply
  /// waits on becomes a background job; without, at the reply's next step.
  /// A reply that ended meanwhile is sent `text` as a new message instead.
  ///
  /// - Returns: Whether the server took it.
  @discardableResult
  public func steer(_ text: String, interrupts: Bool = true) async -> Bool {
    do {
      let steered = try await connection.steer(SteerMessage(
        conversation: id, text: text, at: minter.now(), message: minter.id(), interrupts: interrupts))
      if steered { return true }
    } catch {
      record(error)
      return false
    }
    return await send(text)
  }

  /// Asks the worker to stop the running reply.
  public func stop() async {
    guard isReplying, !isStopping else { return }
    isStopping = true
    do {
      try await connection.stop(StopReply(command: minter.id(), conversation: id, at: minter.now()))
    } catch {
      isStopping = false
      record(error)
    }
  }

  /// Saves a temporary conversation: it joins history, and its next replies
  /// read and teach memory again.
  public func keep() async {
    do { try await connection.saveConversation(ConversationSave(conversation: id, keep: true, at: minter.now())) } catch {
      record(error)
    }
  }

  /// Shows another version of a message: the branch that goes through the
  /// sibling `version` (one of ``BranchPosition/versions``).
  public func show(version: String) async {
    let save = ConversationSave(conversation: id, activeLeaf: tree.leaf(below: version), at: minter.now())
    do {
      try await hydrateIfCold()
      try await connection.saveConversation(save)
    } catch {
      record(error)
    }
  }

  /// Puts `emoji` on a bubble of `message`; the one it already has, or nil,
  /// takes it off.
  public func react(_ emoji: String?, to message: ChatMessage, bubble: Int) async {
    let current = message.record.tapbacks.first { $0.bubble == bubble }?.emoji
    do {
      try await hydrateIfCold()
      try await connection.saveTapback(MessageTapbackSave(
        conversation: id, message: message.id, bubble: bubble, emoji: emoji == current ? nil : emoji))
    } catch {
      record(error)
    }
  }

  private func markRead() async {
    do { try await connection.markConversationRead(ConversationTarget(conversation: id, at: minter.now())) } catch { record(error) }
  }

  private func send(_ text: String, after parent: String?, attachments: [AttachmentRecord], replyingTo: String?) async -> Bool {
    let request = SendMessage(
      command: minter.id(), conversation: id, newConversation: newConversation(titled: text),
      message: minter.id(), parent: parent, text: text, attachments: attachments, replyTo: replyingTo,
      modelRoute: modelRoute, thinking: thinking, at: minter.now()
    )
    guard let message = request.message else { return await submit(request) }
    var record = MessageRecord(
      owner: conversation?.owner ?? messages.last?.record.owner ?? "", conversation: id, message: message,
      parent: parent, role: .user, text: text, attachments: attachments, state: .sent,
      created: request.at, updated: request.at)
    if let quoted = messages.first(where: { $0.id == replyingTo }) {
      var block = MessageBlock(kind: .text, text: text)
      block.quote = MessageQuote(quoted.record)
      record.blocks = [block]
    }
    outgoing = (record, false)
    rebuild()
    let accepted = await submit(request)
    // Another message may have gone out since.
    if outgoing?.record.message == message {
      if accepted { outgoing?.accepted = true } else { outgoing = nil }
      rebuild()
    }
    return accepted
  }

  private func submit(_ request: SendMessage) async -> Bool {
    do {
      try await hydrateIfCold()
      try await connection.send(request)
      // The pick was for this one chat.
      if request.newConversation != nil { connection.newChatPlace.choice = nil }
      return true
    } catch {
      record(error)
      return false
    }
  }

  /// What creating the conversation needs, or `nil` when it exists.
  private func newConversation(titled text: String) -> NewConversation? {
    guard conversation == nil else { return nil }
    let title = String(text.prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
    return NewConversation(
      project: project, title: title.isEmpty ? "New conversation" : title, kind: newKind,
      folder: newFolder, device: newDevice, bashMode: newBashMode,
      temporary: project == nil ? newTemporary : nil, place: connection.newChatPlace.choice)
  }

  private func record(_ error: any Error) {
    if !(error is CancellationError) { failure = error }
  }
}
