import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

@MainActor
@Suite("Models")
struct ModelTests {
  @MainActor private final class Replies: ConfirmedReplyStore {
    let owner = ClientHarness.account
    var records: [MessageRecord] = []
    var changed: (@MainActor (ReplyWindowChange) -> Void)?
    var observed: Bool { changed != nil }
    func replies(in conversation: String) throws -> [MessageRecord] {
      records.filter { $0.conversation == conversation }
    }
    func record(_ messages: [MessageRecord], in conversation: ConversationRecord) throws {
      #expect(conversation.isListed)
      #expect(messages.count <= ConversationListModel.warmPageSize)
      #expect(messages.allSatisfy { $0.state != .streaming && $0.owner == conversation.owner })
      records = messages
    }
    func observe(_ id: String, onChange: @escaping @MainActor (ReplyWindowChange) -> Void) -> Int {
      changed = onChange
      return 1
    }
    func stopObserving(_ key: Int) { changed = nil }
  }

  @Test("remote replies change and disappear before the replica connects", .timeLimit(.minutes(1)))
  func previewRemoteReplies() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let history = Replies()
    harness.connection.bindReplies(to: history)
    let model = ConversationModel(id: "c1", project: "p1", connection: harness.connection)
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { await model.run() }
      defer { group.cancelAll() }
      try await until { history.observed }
      let update = try #require(history.changed)
      for owner in ["other", history.owner] {
        history.records = [MessageRecord(
          owner: owner, conversation: "c1", message: "one", parent: nil,
          role: .user, text: "First", state: .sent, created: 1, updated: 1)]
        update(.privateRecordsChanged)
        #expect(model.messages.isEmpty == (owner != history.owner))
      }
      history.records.append(MessageRecord(
        owner: history.owner, conversation: "c1", message: "two", parent: "one",
        role: .assistant, text: "Second", state: .sent, created: 2, updated: 2))
      update(.privateRecordsChanged)
      #expect(model.messages.map(\.id) == ["one", "two"])
      history.records.removeAll()
      update(.privateRecordsChanged)
      #expect(model.messages.isEmpty)
      #expect(!model.isSynced)
    }
    #expect(!history.observed)
  }

  @Test("only the completed reply is committed and cancellation ends observation", .timeLimit(.minutes(1)))
  func previewSeedReplies() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let history = Replies()
    harness.connection.bindReplies(to: history)
    let model = ConversationModel(id: "c1", project: "p1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await harness.createProject()
      #expect(await model.send("Hello"))
      try await until { model.isReplying && !model.messages.isEmpty }
      let first = try #require(model.messages.first)
      #expect(history.observed)
      try await harness.finishReply(message: "a1", parent: first.id, text: "Welcome", at: ClientHarness.at + 2)
      try await until { history.records.contains(where: { $0.message == "a1" && $0.text == "Welcome" }) }
      try await until { model.isSynced && model.messages.last?.id == "a1" }
      history.records.removeAll()
      history.changed?(.privateRecordsChanged)
      #expect(model.messages.last?.id == "a1")
      #expect(history.records.isEmpty)
    }
    #expect(!history.observed)
  }

  @Test("a private sidebar seed stays unconfirmed until the live page replaces it", .timeLimit(.minutes(1)))
  func previewSeed() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationListModel(connection: harness.connection)
    let owner = ClientHarness.account
    let title = ConversationRecord(owner: owner, conversation: "one", title: "First", created: 1, updated: 1)
    await model.seedSidebar([title], owner: "another")
    await model.seedSidebar([title, title], owner: owner)
    #expect(model.conversations.isEmpty)
    var local = title
    local.runState = .queued
    await model.seedSidebar([local], owner: owner)
    await model.seedSidebar([title], owner: owner)
    #expect(model.conversations == [local])
    #expect(model.conversations.first?.runState == .queued)
    var renamed = title
    renamed.title = "Renamed"
    renamed.updated = 2
    await model.seedSidebar([renamed], owner: owner)
    #expect(model.conversations == [renamed])
    await model.seedSidebar([], owner: "another")
    #expect(model.conversations == [renamed])
    await model.seedSidebar([], owner: owner)
    #expect(model.conversations.isEmpty)
    await model.seedSidebar([title], owner: owner)
    #expect(!model.isSynced)
    var confirmed = [ConversationPage]()
    model.recordConfirmedPage { confirmed.append($0) }
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced && model.conversations.isEmpty }
      #expect(confirmed.last?.conversations.isEmpty == true)
      await model.seedSidebar([title], owner: owner)
      #expect(model.conversations.isEmpty)
    }
  }

  @Test("a conversation streams a reply, branches on edit and switches versions", .timeLimit(.minutes(1)))
  func conversationBranches() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", project: "p1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await harness.createProject()
      #expect(await model.send("hi") == true)
      try await until { model.messages.map(\.text) == ["hi"] }
      try await until { model.isReplying }
      let user = try #require(model.messages.first)

      // The worker streams a reply.
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        let text = try await rows.streams().begin(id: "harmony:ada:a1:text")
        try await rows.save(
          MessageRecord(owner: "ada", conversation: "c1", message: "a1", parent: user.id, role: .assistant, text: "",
                        state: .streaming, textStream: text, created: ClientHarness.at + 1, updated: ClientHarness.at + 1))
      }
      try await harness.server.change { run in
        try await HarmonyRows(run).streams().append("harmony:ada:a1:text", sequence: Number(Int64(0)), content: "Hello")
      }
      try await until { model.messages.last?.text == "Hello" && model.messages.last?.isStreaming == true }

      // The reply ends; opening the conversation clears its unread mark.
      try await harness.finishReply(message: "a1", parent: user.id, text: "Hello there", at: ClientHarness.at + 2)
      try await until { !model.isReplying && model.messages.last?.text == "Hello there" }
      try await until { model.conversation?.unread == false }

      // Editing the first message makes a second version.
      #expect(await model.edit(user, to: "hey", attachments: user.attachments) == true)
      try await until { model.messages.map(\.text) == ["hey"] }
      #expect(model.messages[0].position.versions.count == 2)
      #expect(model.messages[0].position.index == 1)

      // Showing the first version brings its reply back.
      await model.show(version: user.id)
      try await until { model.messages.map(\.text) == ["hi", "Hello there"] }
      #expect(model.messages[0].position.index == 0)
    }
  }

  @Test("a second send is refused while a reply runs, and stop queues a stop command", .timeLimit(.minutes(1)))
  func refusedAndStop() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", project: "p1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await harness.createProject()
      #expect(await model.send("one") == true)
      #expect(await model.send("two") == false)
      #expect(model.failure as? HarmonyError == .replyAlreadyRunning)
      model.dismissFailure()
      // The stop button shows once the conversation shows the reply running.
      try await until { model.isReplying }
      await model.stop()
      #expect(model.failure == nil)
      let stops = try await harness.server.change { run in
        try await HarmonyRows(run).all(CommandRecord.self, where: [.equals("owner", "ada")]).filter { $0.kind == .stop }
      }
      #expect(stops.count == 1)
    }
  }

  @Test("the list splits conversations and counts unread", .timeLimit(.minutes(1)))
  func list() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationListModel(connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await harness.createProject()
      for (index, id) in ["c1", "c2", "c3"].enumerated() {
        try await harness.connection.saveConversation(
          ConversationSave(conversation: id, project: "p1", title: id, at: ClientHarness.at + Int64(index)))
      }
      try await until { model.sections(in: "p1").recent.count == 3 }
      #expect(model.sections(in: "p1").recent.map(\.conversation) == ["c3", "c2", "c1"])

      let all = model.sections(in: "p1").recent
      await model.setPinned(true, all[2])
      await model.setArchived(true, all[0])
      try await until { model.sections(in: "p1").archived.count == 1 }
      let sections = model.sections(in: "p1")
      #expect(sections.pinned.map(\.conversation) == ["c1"])
      #expect(sections.archived.map(\.conversation) == ["c3"])
      #expect(sections.recent.map(\.conversation) == ["c2"])

      try await harness.finishReply(message: "a1", parent: "none", text: "x", conversation: "c2", at: ClientHarness.at + 10)
      try await until { model.unreadCount == 1 }
      await model.markRead(model.sections(in: "p1").recent[0])
      try await until { model.unreadCount == 0 }

      await model.delete(model.sections(in: "p1").recent[0])
      try await until { model.sections(in: "p1").recent.isEmpty }
      #expect(model.projects.map(\.title) == ["Personal"])
    }
  }

  @Test("the sidebar's Recents hold every conversation, chats and work alike", .timeLimit(.minutes(1)))
  func recentsHoldChatsAndWork() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationListModel(connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      let saved: [(String, ConversationKind)] = [
        ("chat-1", .chat), ("work-1", .work), ("chat-2", .chat), ("work-2", .work), ("work-3", .work),
      ]
      for (index, (id, kind)) in saved.enumerated() {
        try await harness.connection.saveConversation(
          ConversationSave(
            conversation: id, title: id, kind: kind, folder: kind == .work ? "/w/tessera" : nil,
            at: ClientHarness.at + Int64(index)))
      }
      try await until { model.sections.recent.count == saved.count }
      #expect(model.sections.recent.map(\.conversation) == saved.reversed().map(\.0))
      #expect(Set(model.sections.recent.map(\.kind)) == [.chat, .work])
    }
  }

  @Test("an opened sub-agent stays out of the list", .timeLimit(.minutes(1)))
  func openedSubagentIsUnlisted() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for id in ["detective", "main"] {
        var record = ConversationRecord(
          owner: ClientHarness.account, conversation: id, title: id, created: ClientHarness.at, updated: ClientHarness.at)
        if id == "detective" { record.parent = "main" }
        try await rows.save(record)
      }
    }
    let list = ConversationListModel(connection: harness.connection)
    let opened = ConversationModel(id: "detective", connection: harness.connection)
    try await harness.running(alongside: [{ await list.run() }, { await opened.run() }]) {
      try await harness.connection.trackConversation("detective")
      try await until { opened.conversation?.parent == "main" && list.isSynced }
      // Followed after the sub-agent, so its row arrives after it.
      try await harness.connection.trackConversation("main")
      try await Task.sleep(for: .milliseconds(300))
      #expect(list.conversations.map(\.conversation) == ["main"])
    }
  }

  @Test("tracked conversations survive a new tracking instance")
  func trackedConversationsPersist() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "harmony-tracked-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
      do {
        try FileManager.default.removeItem(at: directory)
      } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let original = try ConversationTracking(directory: directory)
    try await original.track("old-chat")
    let reopened = try ConversationTracking(directory: directory)
    var iterator = await reopened.snapshots().makeAsyncIterator()
    #expect(await iterator.next() == ["old-chat"])
  }

  @Test("a slow reader skips intermediate opens and a revisit protects the oldest chat", .timeLimit(.minutes(1)))
  func trackedConversationsCoalesce() async throws {
    let tracking = try ConversationTracking()
    var iterator = await tracking.snapshots().makeAsyncIterator()
    #expect(await iterator.next() == [])

    // Leave the reader idle for the whole burst. Its next snapshot must
    // already contain the last open, with no backlog to drain.
    let ids = (0..<10_000).map { "chat-\($0)" }
    let start = ContinuousClock.now
    for id in ids { try await tracking.track(id) }
    let recent = try #require(await iterator.next())
    print("Tracked \(ids.count) rapid chat opens in \(start.duration(to: .now))")
    #expect(recent == Array(ids.suffix(32)))

    let revisited = try #require(recent.first)
    try await tracking.track(revisited)
    try await tracking.track("next")
    let refreshed = try #require(await iterator.next())
    #expect(refreshed == Array(recent.dropFirst(2)) + [revisited, "next"])
  }

  @Test("an older chat leaves the list on eviction and returns when reopened", .timeLimit(.minutes(1)))
  func trackedConversationEviction() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let older = (0..<33).map { "older-\($0)" }
    let page = (0..<50).map { "recent-\($0)" }
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for (index, id) in (older + page).enumerated() {
        let time = ClientHarness.at + Int64(index)
        try await rows.save(ConversationRecord(
          owner: ClientHarness.account, conversation: id, title: id, created: time, updated: time))
      }
    }

    let list = ConversationListModel(connection: harness.connection)
    try await harness.running(alongside: [{ await list.run() }]) {
      let firstPage = Array(page.reversed())
      try await until { list.isSynced && list.conversations.map(\.conversation) == firstPage }
      try await harness.connection.trackConversation(older[0])
      try await until { list.conversations.last?.conversation == older[0] }

      for id in older.dropFirst() { try await harness.connection.trackConversation(id) }
      let afterEviction = firstPage + Array(older.dropFirst().reversed())
      try await until { list.conversations.map(\.conversation) == afterEviction }

      try await harness.connection.trackConversation(older[0])
      let afterReopening = firstPage + Array(older.dropFirst(2).reversed()) + [older[0]]
      try await until { list.conversations.map(\.conversation) == afterReopening }
    }
  }

  @Test("recent conversations are bounded and a requested older chat stays live", .timeLimit(.minutes(1)))
  func selectiveConversations() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for index in 0..<70 {
        let id = "c\(index)"
        try await rows.save(ConversationRecord(
          owner: ClientHarness.account, conversation: id, title: id,
          created: ClientHarness.at + Int64(index), updated: ClientHarness.at + Int64(index)))
      }
    }
    let list = ConversationListModel(connection: harness.connection)
    try await harness.running(alongside: [{ await list.run() }]) {
      try await until { list.isSynced && list.conversations.count == 50 }
      #expect(!list.conversations.contains { $0.conversation == "c0" })
      try await harness.connection.trackConversation("c0")
      try await until { list.conversations.contains { $0.conversation == "c0" } }
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        var row = try #require(await rows.find(ConversationRecord.Key(owner: ClientHarness.account, conversation: "c0")))
        row.title = "Changed remotely"
        try await rows.save(row)
      }
      try await until { list.conversations.first { $0.conversation == "c0" }?.title == "Changed remotely" }
    }
  }

  @Test("login affinity is set per provider and survives other preference edits", .timeLimit(.minutes(1)))
  func loginAffinity() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let preferences = PreferencesModel(connection: harness.connection)
    try await harness.running(alongside: [{ await preferences.run() }]) {
      try await until { preferences.isSynced }
      #expect(preferences.preferences?.keepsConversations(on: .openai) == true)
      #expect(preferences.preferences?.keepsConversations(on: .claude) == false)

      await preferences.setKeepsConversations(true, on: .claude)
      try await until { preferences.preferences?.loginAffinity == [.claude, .openai] }
      await preferences.setKeepsConversations(false, on: .openai)
      try await until { preferences.preferences?.loginAffinity == [.claude] }

      await preferences.setProfile("Kept")
      try await until { preferences.preferences?.profile == "Kept" }
      #expect(preferences.preferences?.loginAffinity == [.claude])
    }
  }

  @Test("preferences keep favorites and the home model; the catalog names models", .timeLimit(.minutes(1)))
  func preferencesAndCatalog() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let preferences = PreferencesModel(connection: harness.connection)
    let catalog = ModelCatalogModel(connection: harness.connection)
    try await harness.running(alongside: [{ await preferences.run() }, { await catalog.run() }]) {
      let route = ModelRoute(provider: "anthropic", model: "claude")
      try await until { preferences.isSynced && catalog.isSynced }
      await preferences.toggleFavorite(route, thinking: "high")
      try await until { preferences.isFavorite(route, thinking: "high") }
      #expect(!preferences.isFavorite(route))
      await preferences.setHome(route, thinking: "low")
      try await until { preferences.homeModel == route }
      #expect(preferences.homeThinking == "low")
      #expect(preferences.favorites.count == 1)
      await preferences.toggleFavorite(route, thinking: "high")
      try await until { preferences.favorites.isEmpty }

      #expect(catalog.displayName(for: route) == "claude")
      try await harness.server.change { run in
        try await HarmonyRows(run).save(
          ProviderRecord(
            provider: "anthropic", name: "Anthropic", available: true,
            models: [CatalogModel(model: "claude", displayName: "Claude", reasoningEfforts: ["low", "high"])]))
      }
      try await until { catalog.displayName(for: route) == "Claude" }
      #expect(catalog.reasoningEfforts(for: route) == ["low", "high"])
      // Anthropic's models need the account's own Claude login.
      #expect(catalog.availableProviders.isEmpty)
      try await harness.server.change { run in
        try await HarmonyRows(run).save(
          ModelLoginRecord(
            owner: ClientHarness.account, login: "l1", provider: .claude, email: "a@example.com", order: 0,
            access: "a", refresh: "r", expires: 0, created: 0, updated: 0))
      }
      try await until { catalog.availableProviders.count == 1 }
    }
  }
}
