import KwiftDB

/// The bot queries (docs/DATA.md, Queries).
public enum BotQueries {
  static var all: [QueryFunction] { [bot, tasks, status, history] }

  static let bot = QueryFunction(name: HarmonyQueryName.bot.rawValue) { run, caller, arguments in
    let target = try Check.arguments(BotTarget.self, from: arguments)
    let row = try await HarmonyRows(run).find(BotRecord.Key(owner: caller.owner, bot: target.bot))
    return try row.map(Check.answer) ?? .null
  }

  static let history = QueryFunction(name: HarmonyQueryName.botHistory.rawValue) { run, caller, arguments in
    let query = try Check.arguments(BotHistoryQuery.self, from: arguments)
    let owner = try caller.owner
    let rows = HarmonyRows(run)
    let thread = BotRecord.conversationID(for: query.bot)
    guard try await rows.find(BotRecord.Key(owner: owner, bot: query.bot)) != nil,
          let record = try await rows.find(ConversationRecord.Key(owner: owner, conversation: thread)) else {
      throw FunctionFailure.refused("no such Bot")
    }
    var cursor = record.activeLeaf
    var offset = 0
    if let after = query.after {
      let parts = after.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
      guard parts.count == 2, let start = Int(parts[0]), start >= 0, !parts[1].isEmpty else {
        throw FunctionFailure.refused("invalid message cursor")
      }
      offset = start
      cursor = String(parts[1])
    }
    var items: [BotPost] = []
    // Keep host responses small even when a single model answer is long.
    var remaining = 48 * 1024
    for _ in 0..<20 {
      guard let message = cursor, remaining > 3 else { break }
      let key = MessageRecord.Key(owner: owner, conversation: thread, message: message)
      guard let post = try await rows.find(key) else { throw FunctionFailure.refused("no such Bot message") }
      let bytes = post.text.utf8
      guard offset <= bytes.count else { throw FunctionFailure.refused("invalid message offset") }
      let start = bytes.index(bytes.startIndex, offsetBy: offset)
      guard start == bytes.endIndex || bytes[start] & 0xC0 != 0x80 else {
        throw FunctionFailure.refused("invalid text boundary")
      }
      var end = bytes.index(start, offsetBy: min(remaining, bytes.count - offset))
      while end < bytes.endIndex && bytes[end] & 0xC0 == 0x80 { end = bytes.index(before: end) }
      let partial = end != bytes.endIndex
      let text = String(decoding: bytes[start..<end], as: UTF8.self)
      remaining -= text.utf8.count
      items.append(BotPost(id: message, role: post.role, state: post.state, text: text,
        replyingTo: post.quote?.message, attachments: post.attachments.count, created: post.created, continues: partial))
      if partial {
        offset += text.utf8.count
        break
      }
      offset = 0
      cursor = post.parent
    }
    return try Check.answer(BotHistoryPage(items: items, next: cursor.map { "\(offset):\($0)" }))
  }

  static let status = QueryFunction(name: HarmonyQueryName.botStatus.rawValue) { run, caller, arguments in
    let target = try Check.arguments(BotTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    guard let bot = try await rows.find(BotRecord.Key(owner: caller.owner, bot: target.bot)) else { return .null }
    return try Check.answer(try await summary(bot, rows: rows))
  }

  static let tasks = QueryFunction(name: HarmonyQueryName.botTasks.rawValue) { run, caller, arguments in
    let request = try Check.arguments(BotTaskQuery.self, from: arguments)
    return try Check.answer(try await taskPage(request, owner: caller.owner, size: 25, rows: HarmonyRows(run)))
  }

  /// One page of `owner`'s tasks, at most `size`, most recently updated
  /// first. The Chat Bot's `check_tasks` tool reads it too.
  public static func taskPage(
    _ request: BotTaskQuery, owner: String, size: Int, rows: HarmonyRows
  ) async throws -> BotTaskPage {
    let positions = try await rows.taskPositions(owner: owner, request: request, size: size + 1)
    var items: [BotTask] = []
    for entry in positions.prefix(size) {
      guard let bot = try await rows.find(BotRecord.Key(owner: owner, bot: entry.bot)), bot.kind == .agent else { continue }
      items.append(try await summary(bot, rows: rows, previewOnly: true))
    }
    return BotTaskPage(items: items, next: positions.count > size ? positions[size - 1].position : nil)
  }

  /// One of `owner`'s tasks with the whole of its thread's last message; nil
  /// when there is no such task.
  public static func task(
    _ bot: String, owner: String, rows: HarmonyRows
  ) async throws -> (task: BotTask, lastMessage: String)? {
    guard let record = try await rows.find(BotRecord.Key(owner: owner, bot: bot)), record.kind == .agent else { return nil }
    let thread = try await rows.find(ConversationRecord.Key(owner: owner, conversation: record.conversationID))
    return (try await summary(record, rows: rows), try await lastText(of: record, in: thread, rows: rows))
  }

  /// The text of the thread's last message, or the assignment when it has none.
  private static func lastText(
    of bot: BotRecord, in thread: ConversationRecord?, rows: HarmonyRows
  ) async throws -> String {
    guard let leaf = thread?.activeLeaf,
      let message = try await rows.find(MessageRecord.Key(owner: bot.owner, conversation: bot.conversationID, message: leaf)),
      !message.text.isEmpty
    else { return bot.instructions }
    return message.text
  }

  private static func summary(_ bot: BotRecord, rows: HarmonyRows, previewOnly: Bool = false) async throws -> BotTask {
    let owner = bot.owner
    let thread = try await rows.find(ConversationRecord.Key(owner: owner, conversation: bot.conversationID))
    let text = try await lastText(of: bot, in: thread, rows: rows)
    let timer = try await rows.find(TimerRecord.Key(owner: owner, timer: bot.conversationID))
    let active = timer?.target == .bot && timer?.state == .active
    var definition = bot
    if previewOnly { definition.instructions = "" }
    return BotTask(bot: definition, conversation: thread.map(BotThreadStatus.init), preview: String(text.prefix(180)),
      nextRun: active && bot.enabled ? timer?.nextRun : nil, schedule: active ? timer?.schedule : nil)
  }
}
