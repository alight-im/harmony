import Foundation
import KwiftDB

/// `harmony-send` and `harmony-stop`: the mutations that ask the worker for
/// something. They only record the request; the model runs on the server.
public enum SendMutations {
  static let send = MutationFunction(name: HarmonyMutationName.send.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let send = try Check.arguments(SendMessage.self, from: arguments)
    return .text(try await record(send, owner: owner, rows: HarmonyRows(run)))
  }

  /// Records `send` for `owner`: its message (or the retried one), the reply
  /// command, and the conversation queued for it. Answers the message the
  /// reply answers. The worker sends with it too, for a sub-agent's report
  /// (docs/DATA.md, Sub-agents).
  public static func record(_ send: SendMessage, owner: String, rows: HarmonyRows) async throws -> String {
    try Check.id(send.command, "command")
    try Check.id(send.conversation, "conversation")
    guard send.text.count <= Check.maximumText else { throw FunctionFailure.refused("message too long") }

    var conversation = try await conversation(send, owner: owner, rows: rows)
    if conversation.botID == BotRecord.chatID { try await BotAccess.check(owner: owner, rows: rows) }
    guard conversation.coldBlob == nil else {
      throw FunctionFailure.refused("conversation is archived in cold storage; hydrate first")
    }
    guard try await rows.find(CommandRecord.Key(owner: owner, command: send.command)) == nil else {
      throw FunctionFailure.refused("request already exists")
    }

    if send.restoringUnsent == true {
      guard conversation.runState == .idle, send.retry == nil,
            let failed = conversation.unsent, failed.text == send.text,
            failed.attachments == send.attachments, failed.replyTo == send.replyTo else {
        throw FunctionFailure.refused("failed message changed before retry")
      }
    }

    // Resolve the send/steer choice on the leader. A client reading first
    // could race a turn finishing or another device beginning one.
    if conversation.runState != .idle {
      guard conversation.botID != nil, let id = send.message, send.retry == nil,
            send.replyTo == nil, send.attachments.isEmpty, send.modelRoute == nil, send.thinking == nil else {
        throw FunctionFailure.refused("a reply is already running")
      }
      try Check.id(id, "message")
      guard !send.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw FunctionFailure.refused("message must not be empty")
      }
      guard conversation.events?.contains(where: { $0.event == id }) != true,
            try await rows.find(MessageRecord.Key(owner: owner, conversation: send.conversation, message: id)) == nil else {
        throw FunctionFailure.refused("message already exists")
      }
      let event = ConversationEvent(event: id, kind: .message, text: send.text, interrupts: true, at: send.at)
      try await ConversationEventDelivery.deliver(event, to: send.conversation, owner: owner, rows: rows)
      return id
    }

    let answered: String
    if let retry = send.retry {
      guard let target = try await rows.find(MessageRecord.Key(owner: owner, conversation: send.conversation, message: retry)),
            target.role == .user || target.parts.contains(where: { $0.event != nil })
              || (target.role == .assistant && target.state == .failed) else {
        throw FunctionFailure.refused("no such message to retry")
      }
      answered = target.message
    } else {
      guard let message = send.message else { throw FunctionFailure.refused("missing message id") }
      try Check.id(message, "message")
      guard !send.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !send.attachments.isEmpty else {
        throw FunctionFailure.refused("message must not be empty")
      }
      var blocks: [MessageBlock] = []
      if let source = send.replyTo {
        try Check.id(source, "quoted message")
        guard let original = try await rows.find(MessageRecord.Key(
          owner: owner, conversation: send.conversation, message: source)),
          original.role != .system, original.state == .sent else {
          throw FunctionFailure.refused("no such sent message to quote")
        }
        var block = MessageBlock(kind: .text, text: send.text)
        block.quote = MessageQuote(original)
        blocks.append(block)
      }
      // Bot replies quote a specific message without forking the private thread.
      // Another device may already have advanced the leaf since the client read it.
      let parent = conversation.botID == nil ? send.parent : conversation.activeLeaf
      if let parent {
        guard try await rows.find(MessageRecord.Key(owner: owner, conversation: send.conversation, message: parent)) != nil else {
          throw FunctionFailure.refused("no such parent message")
        }
      }
      guard try await rows.find(MessageRecord.Key(owner: owner, conversation: send.conversation, message: message)) == nil else {
        throw FunctionFailure.refused("message already exists")
      }
      try await rows.save(
        MessageRecord(
          owner: owner, conversation: send.conversation, message: message, parent: parent,
          role: .user, text: send.text, blocks: blocks, attachments: send.attachments, state: .sent,
          created: send.at, updated: send.at
        ))
      try await saveFiles(
        send.attachments, owner: owner, conversation: send.conversation, message: message, at: send.at, rows: rows)
      answered = message
    }

    if let route = send.modelRoute { conversation.modelRoute = route }
    if let thinking = send.thinking { conversation.thinking = thinking.isEmpty ? nil : thinking }
    try await rows.save(
      CommandRecord(
        owner: owner, command: send.command, kind: .reply, conversation: send.conversation,
        message: answered, modelRoute: conversation.modelRoute, thinking: conversation.thinking,
        created: send.at, updated: send.at
      ))
    conversation.runState = .queued
    conversation.failure = nil
    conversation.unsent = nil
    conversation.safeguardStop = nil
    conversation.activeLeaf = answered
    conversation.updated = send.at
    try await rows.save(conversation)
    return answered
  }

  /// Sends a message into a working conversation's reply as a `message`
  /// event (docs/DATA.md, Steering): by default it goes in at once, and the
  /// tool the reply waits on becomes a background job. Answers false for an
  /// idle conversation: that one is sent a message instead.
  static let steer = MutationFunction(name: HarmonyMutationName.steer.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let steer = try Check.arguments(SteerMessage.self, from: arguments)
    guard !steer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw FunctionFailure.refused("message must not be empty")
    }
    guard steer.text.count <= Check.maximumText else { throw FunctionFailure.refused("message too long") }
    if let message = steer.message { try Check.id(message, "message") }
    let rows = HarmonyRows(run)
    guard let conversation = try await rows.find(ConversationRecord.Key(owner: owner, conversation: steer.conversation)) else {
      throw FunctionFailure.refused("no such conversation")
    }
    if let bot = conversation.botID, try await rows.find(BotRecord.Key(owner: owner, bot: bot))?.enabled != true {
      throw FunctionFailure.refused("the Bot is paused or unavailable")
    }
    if conversation.botID == BotRecord.chatID { try await BotAccess.check(owner: owner, rows: rows) }
    guard conversation.runState != .idle else { return .bool(false) }
    let event = ConversationEvent(
      event: steer.message ?? "steer-\(steer.at)", kind: .message, text: steer.text,
      interrupts: steer.isInterrupting ? true : nil, at: steer.at)
    return .bool(try await ConversationEventDelivery.deliver(event, to: steer.conversation, owner: owner, rows: rows))
  }

  static let stop = MutationFunction(name: HarmonyMutationName.stop.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let stop = try Check.arguments(StopReply.self, from: arguments)
    try Check.id(stop.command, "command")
    let rows = HarmonyRows(run)
    guard let conversation = try await rows.find(ConversationRecord.Key(owner: owner, conversation: stop.conversation)) else {
      throw FunctionFailure.refused("no such conversation")
    }
    guard conversation.runState != .idle else { return .bool(false) }
    guard try await rows.find(CommandRecord.Key(owner: owner, command: stop.command)) == nil else {
      throw FunctionFailure.refused("request already exists")
    }
    try await rows.save(
      CommandRecord(owner: owner, command: stop.command, kind: .stop, conversation: stop.conversation, created: stop.at, updated: stop.at))
    return .bool(true)
  }

  /// Lists each attachment whose bytes are stored in the Library (`files`),
  /// once: an edit that carries an attachment again keeps its first row. A
  /// location must be the caller's own key for that attachment.
  private static func saveFiles(
    _ attachments: [AttachmentRecord], owner: String, conversation: String, message: String, at: Int64,
    rows: HarmonyRows
  ) async throws {
    for attachment in attachments {
      guard let location = attachment.location else { continue }
      let key: FileKey
      do { key = try FileKey.file(owner: owner, file: attachment.attachment) } catch {
        throw FunctionFailure.refused("invalid attachment id \(attachment.attachment): \(error)")
      }
      guard key.text == location else {
        throw FunctionFailure.refused("attachment location is not the caller's")
      }
      if let existing = try await rows.find(FileRecord.Key(owner: owner, file: attachment.attachment)) {
        guard let state = existing.previewState else { continue }
        guard state == .pending else {
          throw FunctionFailure.refused("Upload this attachment again before sending.")
        }
      }
      try await rows.save(
        FileRecord(
          owner: owner, file: attachment.attachment, filename: attachment.filename, mimeType: attachment.mimeType,
          size: Int64(attachment.size), location: location, created: at, conversation: conversation, message: message
        ))
    }
  }

  /// The computer a new conversation works on (docs/DATA.md, Where a
  /// conversation works): the one it names, else, from an app that names
  /// none (or Cloud), the computer of the owner's first Work folder at its
  /// `folder`, unless Cloud has a folder there.
  private static func device(of new: NewConversation, owner: String, rows: HarmonyRows) async throws -> String? {
    if let device = new.device { return device }
    guard let path = new.folder else { return nil }
    let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)]).filter { $0.path == path }
    guard !folders.contains(where: { $0.device == nil }) else { return nil }
    return folders.first?.device
  }

  /// The mount a new conversation wants: of its picked Work folder, unless
  /// the folder itself was chosen, for this chat or for the account
  /// (docs/DATA.md, Mounts). Only a Work folder of the owner's is mounted.
  private static func mount(
    for record: ConversationRecord, place: WorkPlaceChoice?, owner: String, rows: HarmonyRows
  ) async throws -> ConversationMount? {
    guard let folder = record.folder else { return nil }
    let preferred = try await rows.find(PreferencesRecord.Key(owner: owner))?.workPlace
    guard (place ?? preferred ?? .mount) == .mount else { return nil }
    let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
    guard folders.contains(where: { $0.path == folder && $0.device == record.device }),
      try await makesMounts(record.device, owner: owner, rows: rows)
    else { return nil }
    return ConversationMount(source: folder)
  }

  /// Whether the computer a conversation's `device` names (nil for Cloud)
  /// reported that it makes mounts.
  private static func makesMounts(_ device: String?, owner: String, rows: HarmonyRows) async throws -> Bool {
    if let device {
      return try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: device))?.mounts == true
    }
    return try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
      .contains { $0.isCloud && $0.mounts == true }
  }

  /// The conversation `send` goes to, made from `newConversation` when it is new.
  private static func conversation(_ send: SendMessage, owner: String, rows: HarmonyRows) async throws -> ConversationRecord {
    if let id = BotRecord.id(forConversation: send.conversation) {
      let key = BotRecord.Key(owner: owner, bot: id)
      guard let bot = try await rows.find(key), bot.enabled,
            let thread = try await rows.find(ConversationRecord.Key(owner: owner, conversation: bot.conversationID)) else {
        throw FunctionFailure.refused("the Bot is paused or unavailable")
      }
      return thread
    }
    if let existing = try await rows.find(ConversationRecord.Key(owner: owner, conversation: send.conversation)) {
      return existing
    }
    guard let new = send.newConversation else { throw FunctionFailure.refused("no such conversation") }
    if new.bashMode == true { try await BashModeAccess.check(owner: owner, rows: rows) }
    var record = ConversationRecord(
      owner: owner, conversation: send.conversation, project: try await rows.project(new.project, owner: owner),
      title: new.title,
      kind: new.kind, modelRoute: send.modelRoute, thinking: send.thinking, folder: new.folder,
      device: try await device(of: new, owner: owner, rows: rows),
      bashMode: new.bashMode == true ? true : nil,
      temporary: new.project == nil ? new.temporary : nil,
      created: send.at, updated: send.at
    )
    if let parent = new.parent {
      // A sub-agent belongs to one of the caller's Work conversations and
      // works in its folder (docs/DATA.md, Sub-agents).
      guard let main = try await rows.find(ConversationRecord.Key(owner: owner, conversation: parent)),
        main.kind == .work
      else { throw FunctionFailure.refused("a sub-agent's parent must be one of your Work conversations") }
      record.parent = parent
      record.kind = .work
      record.folder = main.folder
      record.device = main.device
      record.temporary = nil
      // A mount of its own, starting from what the main agent has, unless it
      // is to share the main agent's folder (docs/DATA.md, Mounts).
      // None under a Bot, which works in its own folder alone.
      if try await BotPlace.isBots(parent, owner: owner, rows: rows) { return record }
      let own = try await rows.find(PreferencesRecord.Key(owner: owner))?.subagentMounts ?? true
      let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
      if (new.place ?? (own ? .mount : .folder)) == .mount, let folder = main.folder, let source = main.shownFolder,
        main.mayWork(in: folder, on: main.device, folders: folders),
        try await makesMounts(main.device, owner: owner, rows: rows)
      {
        record.mount = ConversationMount(source: source, from: folder)
      } else {
        record.mount = main.mount
      }
    } else if BotRecord.id(forConversation: record.conversation) == nil {
      record.mount = try await mount(for: record, place: new.place, owner: owner, rows: rows)
    }
    return record
  }
}
