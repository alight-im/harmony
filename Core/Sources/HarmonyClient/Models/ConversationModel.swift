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

  private var tree = MessageTree([])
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
    guard let conversation, !waiting.isEmpty else { return branchWithWaitingReply }
    // Messages sent into the running reply show after it until it reads
    // them (docs/DATA.md, Steering).
    let pending = MessageRecord(
      owner: conversation.owner, conversation: id, message: Self.waitingMessagesID, parent: messages.last?.id,
      role: .system, text: "", parts: waiting.map(MessagePart.init(event:)), state: .sent,
      created: waiting[0].at, updated: waiting[waiting.count - 1].at)
    return branchWithWaitingReply
      + [ChatMessage(record: pending, position: BranchPosition(versions: [pending.message], index: 0))]
  }

  /// The id of the row holding ``waitingMessages`` in ``shownMessages``.
  public static let waitingMessagesID = "waiting-messages"

  /// ``messages``, and the reply that has not started yet.
  private var branchWithWaitingReply: [ChatMessage] {
    // A `system` message (events, docs/DATA.md, Conversation events) is
    // answered like the person's.
    guard let conversation, conversation.runState != .idle, let last = messages.last, last.role != .assistant else {
      return messages
    }
    let waiting = MessageRecord(
      owner: conversation.owner, conversation: id, message: "\(last.id):reply", parent: last.id,
      role: .assistant, text: "", state: .streaming,
      created: last.record.created, updated: last.record.updated
    )
    return messages + [ChatMessage(record: waiting, position: BranchPosition(versions: [waiting.message], index: 0))]
  }

  /// Whether a reply is queued, running or still streaming.
  public var isReplying: Bool {
    (conversation?.runState ?? .idle) != .idle || messages.last?.isStreaming == true
  }

  /// Subscribes to the conversation and its messages until the calling task
  /// is cancelled. Opening a conversation clears its unread mark.
  public func run() async {
    // The server's answer to clearing the mark can take long, and the
    // conversation must keep showing changes meanwhile.
    let (unreadMarks, unreadMarkSink) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    do {
      try await connection.trackConversation(id)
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

  private func watchMessages() async throws {
    for try await snapshot in connection.messages(in: id) {
      if conversation?.isCold == true, snapshot.value.isEmpty, let coldTree {
        tree = coldTree
        isSynced = true
        rebuild()
        continue
      }
      let built = await MessageTree.building(snapshot.value)
      isSynced = snapshot.isSynced
      tree = built
      connection.warmConversations.store(built, isSynced: snapshot.isSynced, for: id)
      rebuild()
      Self.logger.debug("messages", metadata: [
        "conversation": "\(id)", "rows": "\(snapshot.value.count)", "shown": "\(messages.count)",
        "synced": "\(snapshot.isSynced)", "leaf": "\(conversation?.activeLeaf ?? "-")",
      ])
    }
  }

  private func watchConversation(unreadMarks: AsyncStream<Void>.Continuation) async throws {
    for try await record in connection.conversation(id).values {
      Self.logger.debug("conversation", metadata: [
        "conversation": "\(id)", "found": "\(record != nil)", "run": "\(record.map { "\($0.runState)" } ?? "-")",
      ])
      conversation = record
      if let record { connection.warmConversations.store(record) }
      if let coldBlob = record?.coldBlob {
        if loadedColdSHA256 != coldBlob.sha256 {
          await loadColdSnapshot(coldBlob)
        }
      } else {
        coldTree = nil
        loadedColdSHA256 = nil
      }
      settleModelChoice()
      rebuild()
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
      connection.warmConversations.store(built, isSynced: true, for: id)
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

  private func rebuild() {
    messages = tree.visible(
      activeLeaf: conversation?.activeLeaf,
      skipTrailingFailed: (conversation?.runState ?? .idle) != .idle
    )
    if isStopping, !isReplying { isStopping = false }
  }

  public func dismissFailure() { failure = nil }

  /// Why the last reply failed, as the conversation stores it: every device
  /// shows it in the composer until it is dismissed or a message is sent.
  public var replyFailure: String? {
    guard !isReplying else { return nil }
    return conversation?.failure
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

  /// Resends the failed turn with its own attachments and quote. If the
  /// original remains in history, ask for a new answer to that message.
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
    guard let last = messages.last(where: { $0.role == .user }) else { return false }
    return await retry(last, using: selected, thinking: effort)
  }

  // MARK: Actions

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

  /// Sends `text` as an edited version of `message`: a sibling that follows
  /// `message`'s parent. The conversation then shows the new branch.
  @discardableResult
  public func edit(_ message: ChatMessage, to text: String) async -> Bool {
    await send(text, after: message.record.parent, attachments: message.attachments, replyingTo: message.record.quote?.message)
  }

  /// Answers again the user message `message` is, or answers: a reply that
  /// failed or disappointed is retried by retrying the message before it.
  @discardableResult
  public func retry(_ message: ChatMessage) async -> Bool {
    await retry(message, using: modelRoute, thinking: thinking)
  }

  private func retry(_ message: ChatMessage, using route: ModelRoute?, thinking level: String?) async -> Bool {
    guard let userMessage = message.role == .user ? message.id : message.record.parent else { return false }
    return await submit(SendMessage(
      command: minter.id(), conversation: id, newConversation: newConversation(titled: ""),
      message: nil, parent: nil, text: "", retry: userMessage,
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

  private func markRead() async {
    do { try await connection.markConversationRead(ConversationTarget(conversation: id, at: minter.now())) } catch { record(error) }
  }

  private func send(_ text: String, after parent: String?, attachments: [AttachmentRecord], replyingTo: String?) async -> Bool {
    await submit(SendMessage(
      command: minter.id(), conversation: id, newConversation: newConversation(titled: text),
      message: minter.id(), parent: parent, text: text, attachments: attachments, replyTo: replyingTo,
      modelRoute: modelRoute, thinking: thinking, at: minter.now()
    ))
  }

  private func submit(_ request: SendMessage) async -> Bool {
    do {
      try await hydrateIfCold()
      try await connection.send(request)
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
      temporary: project == nil ? newTemporary : nil)
  }

  private func record(_ error: any Error) {
    if !(error is CancellationError) { failure = error }
  }
}
