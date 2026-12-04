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

  static func store(_ save: BotSave, owner: String, rows: HarmonyRows) async throws -> BotRecord {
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
      updated: max(existing?.updated ?? save.at, save.at))
    try await rows.save(record)
    let key = ConversationRecord.Key(owner: owner, conversation: record.conversationID)
    var thread = try await rows.find(key) ?? record.newThread
    thread.title = record.name
    thread.updated = max(thread.updated, record.updated)
    try await rows.save(thread)
    return record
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
    let send = SendMessage(command: command, conversation: record.conversationID,
      message: command, parent: thread.activeLeaf, text: record.instructions, at: at)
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
