import HarmonyCore
import KwiftDB

/// The worker's mutations, registered with `access: .server` and run on the
/// replication leader (docs/DATA.md, Worker).
///
/// The leader runs them one at a time against its database of record, so
/// "claimed once" is decided here and nowhere else. They may run twice (a
/// call whose outcome was lost is retried), so each one is idempotent.
public enum ServerFunctions {
  /// Harmony's queries and mutations plus the worker's: what a server's
  /// `SyncServer` is given.
  public static func make() throws -> Functions {
    let harmony = try HarmonyFunctions.make()
    return try Functions(queries: harmony.queries, mutations: harmony.mutations + mutations)
  }

  /// The worker's mutations alone.
  static var mutations: [MutationFunction] {
    [
      function(.replyClaim, ReplyMutations.claim),
      function(.replyAppend, ReplyMutations.append),
      function(.replyParts, ReplyMutations.parts),
      function(.replyRenew, ReplyMutations.renew),
      function(.replyFinish, ReplyMutations.finish),
      function(.replyRecover, ReplyMutations.recover),
      function(.stopComplete, ReplyMutations.completeStop),
      SessionMutations.save,
      SetupMutations.installSchema,
      function(.catalogPublish, SetupMutations.publishCatalog),
      function(.memoryRemember, MemoryWorkerMutations.remember),
      function(.memoryDocumentWrite, MemoryWorkerMutations.writeDocument),
      function(.memoryPageWrite, MemoryWorkerMutations.writePage),
      function(.promptCachePin, MemoryWorkerMutations.pin),
      function(.librarianAskClaim, LibrarianAskWorkerMutations.claim),
      function(.librarianAskFinish, LibrarianAskWorkerMutations.finish),
      function(.librarianAsksPrune, LibrarianAskWorkerMutations.prune),
      function(.deviceLogsPrinted, DeviceLogWorkerMutations.deletePrinted),
      function(.modelUsageRecord, ModelUsageWorkerMutations.record),
      function(.modelUsagePrune, ModelUsageWorkerMutations.prune),
      function(.cloudUpdate, CloudWorkerMutations.update),
      function(.cloudWant, CloudWorkerMutations.want),
      function(.modelLoginSave, ModelLoginWorkerMutations.save),
      function(.modelLoginsPrune, ModelLoginWorkerMutations.prune),
      function(.modelLoginUsage, ModelLoginWorkerMutations.usage),
      function(.modelLoginServed, ModelLoginWorkerMutations.served),
      function(.modelLoginRequestUpdate, ModelLoginWorkerMutations.updateRequest),
      function(.conversationLogin, ModelLoginWorkerMutations.recordConversationLogin),
      function(.conversationTitle, ConversationTitleMutations.write),
      function(.tunnelCallStart, TunnelWorkerMutations.start),
      function(.tunnelCallCancel, TunnelWorkerMutations.cancel),
      function(.tunnelCallsPrune, TunnelWorkerMutations.prune),
      function(.conversationLoadedTools, TunnelWorkerMutations.loadTools),
      function(.conversationContext, TunnelWorkerMutations.useContext),
      function(.steeringTake, SubagentWorkerMutations.takeSteering),
      function(.agentReport, SubagentWorkerMutations.report),
      function(.workSwitch, WorkSwitchWorkerMutations.switchToWork),
      function(.accountOwner, AccountWorkerMutations.markOwner),
      function(.accountIdentityLink, AccountWorkerMutations.linkIdentity),
      function(.accountPrograms, AccountWorkerMutations.savePrograms),
      function(.appCatalogPublish, AppWorkerMutations.publishCatalog),
      function(.searchBackfill, SearchBackfillMutations.step),
      function(.pageWrite, PageWorkerMutations.write),
      function(.pageRemove, PageWorkerMutations.remove),
      function(.timerFire, SchedulerWorkerMutations.fire),
      function(.delegateBot, Delegation.commit),
      function(.nameBot, BotNaming.commit),
      function(.pluginRunSend, SchedulerWorkerMutations.send),
      function(.pluginRunSettle, SchedulerWorkerMutations.settle),
      function(.scheduledRunsPrune, SchedulerWorkerMutations.prune),
      function(.reviewCallStart, ReviewWorkerMutations.startCall),
      function(.reviewCallFailed, ReviewWorkerMutations.callFailed),
      function(.reviewWait, ReviewWorkerMutations.wait),
      function(.reviewSnapshot, ReviewWorkerMutations.storeSnapshot),
      function(.reviewJudge, ReviewWorkerMutations.startJudge),
      function(.reviewJudgeAgain, ReviewWorkerMutations.judgeAgain),
      function(.reviewDecide, ReviewWorkerMutations.decide),
      function(.reviewPublished, ReviewWorkerMutations.published),
      function(.reviewFail, ReviewWorkerMutations.fail),
      function(.conversationArchive, ColdBlobWorkerMutations.archive),
      function(.conversationHydrate, ColdBlobWorkerMutations.hydrate),
    ]
  }

  static func function<Arguments: Decodable & Sendable, Answer: Encodable & Sendable>(
    _ name: ServerMutationName,
    _ body: @escaping @Sendable (HarmonyRows, Arguments) async throws -> Answer
  ) -> MutationFunction {
    MutationFunction(name: name.rawValue, access: .server) { run, _, value in
      let arguments = try ValueDecoder().decode(Arguments.self, from: value)
      return try ValueEncoder().encode(try await body(HarmonyRows(run), arguments))
    }
  }

  static func function<Arguments: Decodable & Sendable>(
    _ name: ServerMutationName,
    _ body: @escaping @Sendable (HarmonyRows, Arguments) async throws -> Void
  ) -> MutationFunction {
    MutationFunction(name: name.rawValue, access: .server) { run, _, value in
      try await body(HarmonyRows(run), try ValueDecoder().decode(Arguments.self, from: value))
      return .null
    }
  }
}

/// The bodies of the worker's mutations.
enum ReplyMutations {
  /// Claims the command if it is still queued, starting its assistant
  /// message; nil when someone else won it or its rows are gone.
  static func claim(_ rows: HarmonyRows, _ claim: ReplyClaim) async throws -> ReplyStart? {
    guard var current = try await rows.find(CommandRecord.Key(owner: claim.owner, command: claim.command)),
          current.state == .queued else { return nil }
    let key = ConversationRecord.Key(owner: claim.owner, conversation: current.conversation)
    guard var conversation = try await rows.find(key), let target = current.message,
          let message = try await rows.find(MessageRecord.Key(owner: claim.owner, conversation: current.conversation, message: target))
    else {
      current.state = .failed
      current.failure = "the conversation or message no longer exists"
      current.updated = claim.at
      try await rows.save(current)
      return nil
    }

    current.state = .running
    current.instance = claim.instance
    current.lease = claim.at
    current.updated = claim.at
    try await rows.save(current)

    let streams = await rows.streams()
    let textStream = "harmony:\(claim.owner):\(claim.reply):text"
    let thinkingStream = "harmony:\(claim.owner):\(claim.reply):thinking"
    let textReference = try await streams.begin(id: textStream)
    let thinkingReference = try await streams.begin(id: thinkingStream)
    try await rows.save(
      MessageRecord(
        owner: claim.owner, conversation: current.conversation, message: claim.reply, parent: target,
        role: .assistant, text: "", state: .streaming, model: current.modelRoute,
        textStream: textReference, thinkingStream: thinkingReference, created: claim.at, updated: claim.at
      ))
    conversation.runState = .running
    conversation.activeLeaf = claim.reply
    conversation.updated = claim.at
    try await rows.save(conversation)
    // Only a server-issued assistant message in this branch authorizes a
    // transcript read. A user can choose a message id that happens to be
    // another account's reply id. System events carry no transcript.
    var parent = message.parent
    var base: String?
    while let id = parent {
      let key = MessageRecord.Key(owner: current.owner, conversation: current.conversation, message: id)
      guard let above = try await rows.find(key) else { break }
      if above.role == .assistant {
        base = above.message
        break
      }
      guard above.role == .system else { break }
      parent = above.parent
    }
    let events = message.role == .system ? message.parts.compactMap(\.event) : nil
    return ReplyStart(
      command: current, reply: claim.reply, userText: events == nil ? message.textForReply : "",
      attachments: message.attachments, base: base, events: events,
      textStream: textStream, thinkingStream: thinkingStream
    )
  }

  /// Appends a chunk. Idempotent by sequence: a chunk whose sequence the
  /// stream already holds, or a chunk for a stream that has ended, changes
  /// nothing.
  static func append(_ rows: HarmonyRows, _ append: StreamAppend) async throws {
    let streams = await rows.streams()
    let read = try await streams.readSince(append.stream, cursor: .zero)
    guard read.state == .open, append.sequence >= Int64(read.nextCursor.description) ?? 0 else { return }
    try await streams.append(append.stream, sequence: Number(append.sequence), content: append.text)
  }

  /// Replaces the tool parts and the blocks of a reply that is still streaming.
  static func parts(_ rows: HarmonyRows, _ change: ReplyParts) async throws {
    guard var message = try await rows.find(change.start.replyKey), message.state == .streaming else { return }
    message.parts = change.parts
    if let blocks = change.blocks { message.blocks = blocks }
    message.updated = change.at
    try await rows.save(message)
  }

  /// Renews the lease of a command that is still running.
  static func renew(_ rows: HarmonyRows, _ renewal: LeaseRenewal) async throws {
    guard var command = try await rows.find(renewal.start.command.key), command.state == .running else { return }
    command.lease = renewal.at
    try await rows.save(command)
  }

  /// Ends the reply. A no-op on a reply that is already settled (sent,
  /// failed or cancelled, by an earlier call or by recovery), so a repeated
  /// or late call changes nothing.
  static func finish(_ rows: HarmonyRows, _ finish: ReplyFinish) async throws {
    let start = finish.start
    let message = try await rows.find(start.replyKey)
    var command = try await rows.find(start.command.key)
    if let message {
      guard message.state == .streaming else { return }
    } else if let command {
      guard command.state == .running else { return }
    }

    let streams = await rows.streams()
    let text = try await streams.read(start.textStream)
    let thinking = try await streams.read(start.thinkingStream)
    for (id, read) in [(start.textStream, text), (start.thinkingStream, thinking)] where read.state == .open {
      if finish.outcome == .failed {
        try await streams.fail(id, reason: finish.failure ?? "")
      } else {
        try await streams.complete(id)
      }
    }

    if var message {
      // What streamed is the whole reply, every tool round included; the
      // provider's final text only stands in when nothing streamed.
      let answer = finish.text.flatMap { $0.isEmpty ? nil : $0 }
      message.text = text.content.isEmpty ? (answer ?? "") : text.content
      message.thinking = thinking.content.isEmpty ? nil : thinking.content
      // The blocks were last written when one opened; what streamed since
      // goes at their end.
      message.blocks = MessageRecord.blocks(
        message.blocks, streamedText: message.text, streamedThinking: message.thinking ?? "")
      message.textStream = nil
      message.thinkingStream = nil
      switch finish.outcome {
      case .completed:
        message.state = .sent
        message.usage = finish.usage
        if let model = finish.model { message.model = model }
      case .failed:
        message.state = .failed
        message.failure = finish.failure
      case .cancelled:
        message.state = .cancelled
      }
      message.updated = finish.at
      if finish.outcome == .failed {
        // A failed reply is not kept: the failure is the conversation's.
        try await rows.remove(start.replyKey)
      } else {
        try await rows.save(message)
      }
    }
    // The account pays for a completed reply (Accounts: Spend and the plan's
    // windows); an account with no row gets one on the default plan.
    if finish.outcome == .completed, let charge = finish.charge, charge.cost > 0 {
      let owner = start.command.owner
      let record = try await rows.find(AccountRecord.Key(owner: owner))
        ?? AccountRecord(owner: owner, tier: BuiltInPlans.defaultID, created: finish.at)
      try await rows.save(charge.applied(to: record, at: finish.at))
    }
    // The message it answered goes back to the composer, unless it was a
    // retry of a message other replies still answer.
    let unsent = finish.outcome == .failed ? try await takeUnsent(start, from: rows) : nil

    if command != nil {
      if finish.outcome == .failed {
        command?.state = .failed
        command?.failure = finish.failure
      } else {
        command?.state = .completed
      }
      command?.updated = finish.at
      if let command { try await rows.save(command) }
    }

    if var conversation = try await rows.find(start.conversationKey) {
      conversation.runState = .idle
      switch finish.outcome {
      case .completed:
        conversation.unread = true
        conversation.lastReply = finish.at
        if start.events == nil {
          conversation.failure = nil
          conversation.unsent = nil
        }
      case .failed:
        conversation.failure = finish.failure ?? "The reply failed."
        if start.events == nil { conversation.unsent = unsent?.message }
        conversation.activeLeaf = unsent.map { $0.parent } ?? start.command.message
      case .cancelled:
        break
      }
      conversation.updated = finish.at
      try await ConversationEventDelivery.settlePending(in: &conversation, rows: rows)
      try await rows.save(conversation)
      if finish.outcome == .completed {
        try await WorkspaceSyncScheduling.schedule(conversation, reply: start.reply, at: finish.at, rows: rows)
      }
    }
  }

  /// Removes the message a failed reply answered and hands back its text,
  /// attachments and parent; nil when other replies still answer it.
  private static func takeUnsent(
    _ start: ReplyStart, from rows: HarmonyRows
  ) async throws -> (message: UnsentMessage, parent: String?)? {
    guard let answered = start.command.message else { return nil }
    let key = MessageRecord.Key(owner: start.command.owner, conversation: start.command.conversation, message: answered)
    guard let message = try await rows.find(key), message.role == .user else { return nil }
    let replies = try await rows.all(MessageRecord.self, where: [
      .equals("owner", key.owner), .equals("conversation", key.conversation), .equals("parent", answered),
    ])
    guard replies.isEmpty else { return nil }
    try await rows.remove(key)
    return (UnsentMessage(text: message.text, attachments: message.attachments,
                          replyTo: message.quote?.message), message.parent)
  }

  /// Completes a stop command that is still queued.
  static func completeStop(_ rows: HarmonyRows, _ completion: StopCompletion) async throws {
    guard var current = try await rows.find(CommandRecord.Key(owner: completion.owner, command: completion.command)),
          current.state == .queued else { return }
    current.state = .completed
    current.instance = completion.instance
    current.updated = completion.at
    try await rows.save(current)

    // A reply no instance has started is stopped before it starts: its
    // command ends and the conversation is idle, so no device keeps a
    // running composer for a reply that will never come.
    let key = ConversationRecord.Key(owner: completion.owner, conversation: current.conversation)
    guard var conversation = try await rows.find(key), conversation.runState == .queued else { return }
    let waiting = try await rows.all(CommandRecord.self, where: [.equals("state", CommandState.queued)])
      .filter { $0.owner == completion.owner && $0.conversation == current.conversation && $0.kind == .reply }
    for var reply in waiting {
      reply.state = .completed
      reply.updated = completion.at
      try await rows.save(reply)
    }
    conversation.runState = .idle
    conversation.updated = completion.at
    try await ConversationEventDelivery.settlePending(in: &conversation, rows: rows)
    try await rows.save(conversation)
  }

  /// Requeues abandoned commands (see `WorkerRecovery`).
  static func recover(_ rows: HarmonyRows, _ recovery: Recovery) async throws {
    try await WorkerRecovery.requeue(recovery, in: rows)
  }
}
