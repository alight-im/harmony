import Foundation
import KwiftDB

/// Owner-scoped Bot definitions, launches and durable timer changes.
public enum BotMutations {
  /// Creates or changes one of the caller's bots.
  ///
  /// The owner is the caller's identity, never an argument. A person has one
  /// Chat Bot, stored under the fixed id `BotRecord.chatID`; no other id may
  /// hold a Chat Bot and no Agent Bot may take that id. A saved bot keeps its
  /// kind and its creation time.
  static let save = MutationFunction(name: HarmonyMutationName.botSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(BotSave.self, from: arguments)
    return try Check.answer(try await store(save, owner: owner, rows: HarmonyRows(run)))
  }

  static let edit = MutationFunction(name: HarmonyMutationName.botEdit.rawValue) { run, caller, arguments in
    let edit = try Check.arguments(BotEdit.self, from: arguments)
    let owner = try caller.owner
    let rows = HarmonyRows(run)
    guard edit.name != nil || edit.instructions != nil || edit.enabled != nil else {
      throw FunctionFailure.refused("no Bot fields to edit")
    }
    let prior = try await rows.find(BotRecord.Key(owner: owner, bot: edit.bot))
    guard prior != nil else {
      throw FunctionFailure.refused("no such Bot")
    }
    let change = BotSave(bot: edit.bot, kind: prior?.kind ?? .chat,
      name: edit.name ?? prior?.name ?? BotRecord.defaultName,
      instructions: edit.instructions ?? prior?.instructions ?? "", enabled: edit.enabled, at: edit.at)
    return try Check.answer(try await store(change, owner: owner, rows: rows))
  }

  static let launch = MutationFunction(name: HarmonyMutationName.botStart.rawValue) { run, caller, arguments in
    let request = try Check.arguments(BotLaunch.self, from: arguments)
    return try Check.answer(try await start(request, owner: caller.owner, rows: HarmonyRows(run)))
  }

  static let schedule = MutationFunction(name: HarmonyMutationName.botSchedule.rawValue) { run, caller, arguments in
    let request = try Check.arguments(BotSchedule.self, from: arguments)
    let rows = HarmonyRows(run)
    guard let record = try await rows.find(BotRecord.Key(owner: caller.owner, bot: request.bot)) else {
      throw FunctionFailure.refused("no such Bot")
    }
    try await updateTimer(request.schedule, for: record, at: request.at, rows: rows)
    return .bool(true)
  }

  public static func store(_ save: BotSave, owner: String, rows: HarmonyRows) async throws -> BotRecord {
    try Check.id(save.bot, "bot")
    guard save.bot.utf8.count <= 90, save.name.count <= 160 else {
      throw FunctionFailure.refused("Bot id or name is too long")
    }
    guard !save.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw FunctionFailure.refused("a bot needs a name")
    }
    guard save.instructions.count <= Check.maximumText else {
      throw FunctionFailure.refused("the instructions are too long")
    }
    switch save.kind {
    case .chat:
      guard save.bot == BotRecord.chatID else {
        throw FunctionFailure.refused("a person has one Chat Bot, with the id \(BotRecord.chatID)")
      }
    case .agent:
      guard save.bot != BotRecord.chatID else {
        throw FunctionFailure.refused("the id \(BotRecord.chatID) belongs to the Chat Bot")
      }
    }
    if save.kind == .agent, save.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      throw FunctionFailure.refused("an Agent Bot needs instructions")
    }
    if save.kind == .chat { try await BotAccess.check(owner: owner, rows: rows) }
    let existing = try await rows.find(BotRecord.Key(owner: owner, bot: save.bot))
    if save.kind == .chat && existing == nil && save.enabled != true {
      throw FunctionFailure.refused("finish setting up the Chat Bot first")
    }
    if let existing, existing.kind != save.kind {
      throw FunctionFailure.refused("a bot's kind cannot change")
    }
    let record = BotRecord(
      owner: owner, bot: save.bot, kind: save.kind, name: save.name, instructions: save.instructions,
      enabled: save.enabled ?? existing?.enabled ?? true,
      created: existing?.created ?? save.at,
      updated: max(existing?.updated ?? save.at, save.at),
      computer: existing?.computer)
    try await rows.save(record)
    let key = ConversationRecord.Key(owner: owner, conversation: record.conversationID)
    var thread = try await rows.find(key) ?? record.newThread
    thread.title = record.name
    thread.updated = max(thread.updated, record.updated)
    if record.kind == .chat {
      if existing == nil { try await greet(record, in: &thread, at: save.at, rows: rows) }
      // Also starts check-ins for a Chat Bot set up before they existed.
      try await startCheckIns(for: record, at: save.at, rows: rows)
    }
    try await rows.save(thread)
    return record
  }

  // MARK: Chat Bot

  /// The id of the Chat Bot's first message.
  public static let greetingID = "bot-greeting"

  /// What the Chat Bot says first.
  public static func greeting(name: String) -> String {
    """
    Hey! I'm \(name), your Bot. Text me anytime. I keep working while we're not talking, and I'll text you when I find something worth it.
    \(bubbleBreak)
    Want to give me a different name?
    """
  }

  /// How often the Chat Bot wakes on its own, in minutes.
  public static let checkInMinutes: Int64 = 60

  /// Writes the greeting as the thread's first message, from the Bot, so
  /// every device shows it and the Bot knows it said it.
  private static func greet(_ bot: BotRecord, in thread: inout ConversationRecord, at: Int64, rows: HarmonyRows) async throws {
    guard thread.activeLeaf == nil,
      try await rows.find(MessageRecord.Key(owner: bot.owner, conversation: thread.conversation, message: greetingID)) == nil
    else { return }
    try await rows.save(MessageRecord(
      owner: bot.owner, conversation: thread.conversation, message: greetingID, parent: nil,
      role: .assistant, text: greeting(name: bot.name), state: .sent, created: at, updated: at))
    thread.activeLeaf = greetingID
  }

  /// Starts the Chat Bot's hourly wake (``ConversationEventKind/checkIn``).
  private static func startCheckIns(for bot: BotRecord, at: Int64, rows: HarmonyRows) async throws {
    let key = TimerRecord.Key(owner: bot.owner, timer: bot.conversationID)
    guard try await rows.find(key) == nil else { return }
    let schedule = TimerSchedule.every(checkInMinutes, from: at)
    guard let next = schedule.next(after: at) else { return }
    try await rows.save(TimerRecord(
      owner: bot.owner, timer: bot.conversationID, target: .bot, schedule: schedule, nextRun: next,
      createdBy: bot.bot, created: at, updated: at))
  }

  /// What the Chat Bot reads when it wakes on its own at `at`, with what it
  /// keeps an eye on (``BotWatchList``).
  static func checkInText(watching list: String, at: Int64) -> String {
    let time = Date(timeIntervalSince1970: Double(at) / 1000).formatted(.iso8601)
    return """
      Check-in, \(time) (UTC). Nobody wrote to you: this turn is yours.

      Your watch list:
      \(list.isEmpty ? "(empty)" : list)

      Do something useful now. Pick one to three entries that may have moved and that you did not look up in your \
      last check-ins, and look them up. When the list has nothing to do, take something they love or are working \
      on, from their profile, their pages or this conversation, and look for real news about it, or something near \
      them they would enjoy. Check a fact at its source before you text it.

      Text them only what is new, true and worth it to them: what happened, why they would care, and the link. Then \
      take the entry off your list with watch_list, and add what you found worth following. Hold what can wait when \
      it is night where they live. When nothing is worth a text, answer with exactly \(quietAnswer) and nothing else.
      """
  }

  /// The marker a check-in answers with when it has nothing to say; the
  /// apps do not show such an answer.
  public static let quietAnswer = "[quiet]"

  /// The marker the Chat Bot starts a new bubble with. Nothing else splits its
  /// reply, and nobody is shown it.
  public static let bubbleBreak = "[next]"

  /// The bubbles of the Chat Bot's `reply`, as it split them. A bubble is one
  /// running text: paragraphs the Bot wrote in it follow each other in it.
  public static func bubbles(of reply: String) -> [String] {
    reply.components(separatedBy: bubbleBreak).map(runningText).filter { !$0.isEmpty && $0 != quietAnswer }
  }

  /// `bubble` without blank lines. A single line break stays: the Bot writes
  /// one only in a list or code it was asked for.
  private static func runningText(_ bubble: String) -> String {
    bubble.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      .split { $0.allSatisfy(\.isWhitespace) }
      .map { $0.joined(separator: "\n") }
      .joined(separator: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Wakes the Chat Bot for its hourly check-in, run by the scheduler. Skips
  /// a paused Bot, a plan without the Bot, and a thread that is busy or cold.
  ///
  /// - Returns: Whether a check-in turn was started.
  public static func checkIn(owner: String, due: Int64, at: Int64, rows: HarmonyRows) async throws -> Bool {
    guard let bot = try await rows.find(BotRecord.Key(owner: owner, bot: BotRecord.chatID)), bot.enabled,
      try await BotAccess.allows(owner: owner, rows: rows),
      let thread = try await rows.find(ConversationRecord.Key(owner: owner, conversation: bot.conversationID)),
      thread.runState == .idle, !thread.isCold
    else { return false }
    let list = try await BotWatchList.content(owner: owner, rows: rows)
    let event = ConversationEvent(
      event: "check-in-\(due)", kind: .checkIn, text: checkInText(watching: list, at: at), at: at)
    return try await ConversationEventDelivery.deliver(event, to: bot.conversationID, owner: owner, rows: rows)
  }

  /// Queues a real worker turn. The same mutation serves direct launches
  /// and the Chat Bot's server-side delegation tool.
  public static func start(_ request: BotLaunch, owner: String, rows: HarmonyRows) async throws -> BotRecord {
    let save = request.definition
    guard save.kind == .agent, save.enabled != false else {
      throw FunctionFailure.refused("only enabled Agent Bots can start tasks")
    }
    let record = try await store(save, owner: owner, rows: rows)
    if let schedule = request.schedule { try await updateTimer(schedule, for: record, at: save.at, rows: rows) }
    try await queue(record, command: request.command, at: save.at, rows: rows)
    return record
  }

  /// Consumes a wake in the same leader transaction as its scheduler cursor.
  /// Skips a paused or busy Bot instead of making concurrent turns.
  public static func consume(_ wake: BotWakeRecord, at: Int64, rows: HarmonyRows) async throws -> Bool {
    guard let pending = try await rows.find(wake.key),
          let definition = try await rows.find(BotRecord.Key(owner: pending.owner, bot: pending.bot)),
          definition.kind == .agent, definition.conversationID == wake.timer else { return false }
    try await rows.remove(wake.key)
    guard definition.enabled,
          let thread = try await rows.find(ConversationRecord.Key(owner: pending.owner, conversation: pending.timer)),
          thread.runState == .idle, !thread.isCold else { return false }
    let command = "timer-\(pending.timer)-\(pending.due)"
    if try await rows.find(CommandRecord.Key(owner: pending.owner, command: command)) != nil { return false }
    try await queue(definition, command: command, at: at, rows: rows)
    return true
  }

  private static func queue(_ record: BotRecord, command: String, at: Int64, rows: HarmonyRows) async throws {
    let key = ConversationRecord.Key(owner: record.owner, conversation: record.conversationID)
    guard let thread = try await rows.find(key), thread.runState == .idle else {
      throw FunctionFailure.refused("this Bot already has a running assignment")
    }
    // A task answers with the model picked in its own thread, else with the
    // Chat Bot's: nobody picks one for a task the Bot starts itself.
    var model = (route: thread.modelRoute, thinking: thread.thinking)
    if model.route == nil {
      let chat = ConversationRecord.Key(owner: record.owner, conversation: BotRecord.chatConversationID)
      if let chat = try await rows.find(chat) { model = (chat.modelRoute, chat.thinking) }
    }
    let send = SendMessage(command: command, conversation: record.conversationID,
      message: command, parent: thread.activeLeaf, text: record.instructions,
      modelRoute: model.route, thinking: model.thinking, at: at)
    _ = try await SendMutations.record(send, owner: record.owner, rows: rows)
  }

  private static func updateTimer(_ schedule: TimerSchedule?, for bot: BotRecord, at: Int64, rows: HarmonyRows) async throws {
    guard bot.kind == .agent,
          let thread = try await rows.find(ConversationRecord.Key(owner: bot.owner, conversation: bot.conversationID)) else {
      throw FunctionFailure.refused("only an Agent Bot has a task schedule")
    }
    let key = TimerRecord.Key(owner: bot.owner, timer: bot.conversationID)
    let prior = try await rows.find(key)
    guard prior == nil || prior?.target == .bot else { throw FunctionFailure.refused("timer id is reserved") }
    if let schedule {
      do {
        try schedule.validate()
      } catch {
        throw FunctionFailure.refused(error.description)
      }
      guard (0...253_402_300_799_999).contains(at), (schedule.start ?? 0) >= 0,
            !bot.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let next = schedule.next(after: at), next <= 253_402_300_799_999 else {
        throw FunctionFailure.refused("a scheduled Bot needs instructions and a future occurrence")
      }
      let timer = TimerRecord(owner: bot.owner, timer: bot.conversationID, target: .bot,
        schedule: schedule, nextRun: next, createdBy: bot.bot, created: prior?.created ?? at, updated: at)
      try await rows.save(timer)
    } else if prior != nil {
      try await rows.remove(key)
    } else {
      return
    }
    var changed = thread
    changed.updated = max(thread.updated, at)
    try await rows.save(changed)
  }
}
