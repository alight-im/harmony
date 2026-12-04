import Foundation
import HarmonyCore
import KwiftDB
import Testing

@Suite("Private Bot conversations")
struct TaskTimelineTests {
  /// Puts `owner` on a paid plan, which the Chat Bot comes with.
  private static func subscribe(_ owner: String, harness: SyncHarness) async throws {
    try await harness.server.change { run in
      try await HarmonyRows(run).save(AccountRecord(owner: owner, tier: "pro", created: 1))
    }
  }

  @Test func firstMessageAndDelegatedTaskArePrivateAndRunnable() async throws {
    let harness = try await SyncHarness()
    try await Self.subscribe("personal", harness: harness)
    let personal = try await harness.replica("personal")
    let work = try await harness.replica("work")
    try await Self.pay(for: ["personal"], harness: harness)
    let send = SendMessage(command: "greet", conversation: BotRecord.chatConversationID,
      message: "one", parent: nil, text: "Hello", at: 100)
    _ = try await personal.mutate(name: HarmonyMutationName.send.rawValue, arguments: ValueEncoder().encode(send))
    try await harness.sync(personal)
    let missing = try await harness.server.change { run in
      try await HarmonyRows(run).find(BotRecord.Key(owner: "personal", bot: BotRecord.chatID))
    }
    #expect(missing == nil)
    let setup = BotSave(bot: BotRecord.chatID, kind: .chat, name: "Guide", instructions: "", enabled: true, at: 90)
    _ = try await personal.mutate(name: HarmonyMutationName.botSave.rawValue, arguments: ValueEncoder().encode(setup))
    _ = try await personal.mutate(name: HarmonyMutationName.send.rawValue, arguments: ValueEncoder().encode(send))
    try await harness.sync(personal)
    let command = try await harness.server.change { run in
      try await HarmonyRows(run).find(CommandRecord.Key(owner: "personal", command: send.command))
    }
    #expect(command?.state == .queued)
    let assignment = BotSave(bot: "news", kind: .agent, name: "Updates", instructions: "Read my sources", at: 200)
    let request = BotLaunch(assignment, command: "start", schedule: .once(at: 300))
    _ = try await personal.mutate(name: HarmonyMutationName.botStart.rawValue, arguments: ValueEncoder().encode(request))
    try await harness.sync(personal)
    for filter in BotTaskFilter.allCases {
      let page = try await Self.page(personal, harness: harness, filter: filter)
      let item = try #require(page.items.first)
      #expect(item.bot.bot == assignment.bot)
      #expect(item.conversation?.runState == .queued)
      #expect(item.preview == assignment.instructions)
      #expect(item.nextRun == 300)
      #expect(try await Self.page(work, harness: harness, filter: filter).items.isEmpty)
    }
    let (_, chats) = try await harness.subscribe(personal, .conversations)
    #expect(try ValueDecoder().decode([ConversationRecord].self, from: #require(chats)).isEmpty)
    let wrong = BotSchedule(bot: assignment.bot, schedule: nil, at: 250)
    _ = try await work.mutate(name: HarmonyMutationName.botSchedule.rawValue, arguments: ValueEncoder().encode(wrong))
    try await harness.sync(work)
    #expect(try await Self.page(personal, harness: harness, filter: .scheduled).items.count == 1)
    _ = try await personal.mutate(name: HarmonyMutationName.botSchedule.rawValue, arguments: ValueEncoder().encode(wrong))
    try await harness.sync(personal)
    #expect(try await Self.page(personal, harness: harness, filter: .scheduled).items.isEmpty)
    await harness.close()
  }

  @Test func historyPaginatesLongUnicodePostsAndKeepsAccountsSeparate() async throws {
    let harness = try await SyncHarness()
    for owner in ["home", "office"] { try await Self.subscribe(owner, harness: harness) }
    let home = try await harness.replica("home")
    let office = try await harness.replica("office")
    try await Self.pay(for: ["home", "office"], harness: harness)
    let text = String(repeating: "☀️⛅🌧", count: 8_000)
    for (account, body) in [(home, text), (office, "At work")] {
      let setup = BotSave(bot: BotRecord.chatID, kind: .chat, name: "Guide", instructions: "", enabled: true, at: 0)
      _ = try await account.mutate(name: HarmonyMutationName.botSave.rawValue, arguments: ValueEncoder().encode(setup))
      let send = SendMessage(command: "greet", conversation: BotRecord.chatConversationID,
        message: "one", parent: nil, text: body, at: 1)
      _ = try await account.mutate(name: HarmonyMutationName.send.rawValue, arguments: ValueEncoder().encode(send))
      try await harness.sync(account)
    }
    let atWork = try await Self.history(office, harness: harness)
    #expect(atWork.items.first?.text == "At work")
    var page = try await Self.history(home, harness: harness)
    var chunks: [String] = []
    var cursors = Set<String>()
    while true {
      let post = try #require(page.items.first)
      chunks.append(post.text)
      guard let cursor = page.next else { break }
      let isNew = cursors.insert(cursor).inserted
      try #require(isNew)
      page = try await Self.history(home, harness: harness, after: cursor)
    }
    #expect(chunks.joined() == text)
    let terms = try await harness.server.change { run in
      try await HarmonyRows(run).all(SearchTermRecord.self)
    }
    #expect(terms.isEmpty)
    await harness.close()
  }

  /// The Chat Bot comes with paid plans only.
  private static func pay(for owners: [String], harness: SyncHarness) async throws {
    try await harness.server.change { run in
      for owner in owners { try await HarmonyRows(run).save(AccountRecord(owner: owner, tier: "pro", created: 1)) }
    }
  }

  private static func history(_ replica: Replica, harness: SyncHarness, after: String? = nil) async throws -> BotHistoryPage {
    let request = BotHistoryQuery(BotRecord.chatID, after: after)
    let (_, value) = try await harness.subscribe(replica, .botHistory, ValueEncoder().encode(request))
    return try ValueDecoder().decode(BotHistoryPage.self, from: #require(value))
  }

  @Test func editsDoNotOverwriteOtherDevicesAndBusyTurnsAcceptSteering() async throws {
    let harness = try await SyncHarness()
    let phone = try await harness.replica("me")
    let desktop = try await harness.replica("me")
    let save = BotSave(bot: "news", kind: .agent, name: "Updates", instructions: "Summarize", at: 1)
    let request = BotLaunch(save, command: "start")
    _ = try await phone.mutate(name: HarmonyMutationName.botStart.rawValue, arguments: ValueEncoder().encode(request))
    try await harness.sync(phone)
    let edit = BotEdit(save.bot, instructions: "Summarize the latest news", at: 2)
    let rename = BotEdit(save.bot, name: "Briefing", at: 3)
    _ = try await desktop.mutate(name: HarmonyMutationName.botEdit.rawValue, arguments: ValueEncoder().encode(edit))
    _ = try await phone.mutate(name: HarmonyMutationName.botEdit.rawValue, arguments: ValueEncoder().encode(rename))
    try await harness.sync(desktop)
    try await harness.sync(phone)
    let (_, value) = try await harness.subscribe(phone, .botStatus, ValueEncoder().encode(BotTarget(save.bot)))
    let status = try ValueDecoder().decode(BotTask.self, from: #require(value))
    #expect(status.bot.instructions == edit.instructions)
    #expect(status.bot.name == rename.name)
    let first = try await Self.page(phone, harness: harness).items.first
    #expect(first?.bot.instructions.isEmpty == true)
    let steer = SendMessage(command: "follow", conversation: status.bot.conversationID,
      message: "one", parent: nil, text: "Focus on markets", at: 4)
    _ = try await desktop.mutate(name: HarmonyMutationName.send.rawValue, arguments: ValueEncoder().encode(steer))
    try await harness.sync(desktop)
    let pause = BotEdit(save.bot, enabled: false, at: 5)
    _ = try await phone.mutate(name: HarmonyMutationName.botEdit.rawValue, arguments: ValueEncoder().encode(pause))
    try await harness.sync(phone)
    let blocked = SendMessage(command: "paused", conversation: status.bot.conversationID,
      message: "two", parent: nil, text: "Start again", at: 6)
    _ = try await desktop.mutate(name: HarmonyMutationName.send.rawValue, arguments: ValueEncoder().encode(blocked))
    try await harness.sync(desktop)
    let thread = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "me", conversation: status.bot.conversationID))
    }
    #expect(thread?.events?.count == 1)
    #expect(thread?.events?.first?.event == steer.message)
    #expect(thread?.runState == .queued)
    await harness.close()
  }

  @Test func timelineCursorsAtScale() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("me")
    for start in stride(from: 0, to: 1_000, by: 100) {
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        for id in start..<(start + 100) {
          let bot = BotRecord(owner: "me", bot: "id-\(id)", kind: .agent, name: "News", instructions: "Read",
                              created: 1, updated: Int64(id))
          try await rows.save(bot)
          try await rows.save(ConversationRecord(owner: "me", conversation: bot.conversationID, title: bot.name,
            kind: .work, created: bot.created, updated: bot.updated))
        }
      }
    }
    let clock = ContinuousClock()
    let began = clock.now
    let first = try await Self.page(replica, harness: harness)
    let cursor = try #require(first.next)
    let second = try await Self.page(replica, harness: harness, after: cursor)
    print("Bot timeline read of two pages at 1000 tasks \(began.duration(to: clock.now))")
    #expect(first.items.first?.id == "id-999")
    #expect(!second.items.isEmpty && Set(first.items.map(\.id)).isDisjoint(with: second.items.map(\.id)))
    #expect(try await Self.page(replica, harness: harness, filter: .running).items.isEmpty)
    await harness.close()
  }

  private static func page(_ replica: Replica, harness: SyncHarness, filter: BotTaskFilter = .all,
                           after: String? = nil) async throws -> BotTaskPage {
    let request = BotTaskQuery(after: after, filter: filter)
    let (_, value) = try await harness.subscribe(replica, .botTasks, ValueEncoder().encode(request))
    return try ValueDecoder().decode(BotTaskPage.self, from: #require(value))
  }
}
