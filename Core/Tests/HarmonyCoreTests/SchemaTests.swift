import AlightPaperKit
import Foundation
import HarmonyCore
import KwiftDB
import Testing

@Suite("Schema")
struct SchemaTests {
  func withDatabase<T>(_ body: (Database) async throws -> T) async throws -> T {
    let directory = FileManager.default.temporaryDirectory.appending(path: "harmony-schema-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
      do {
        try FileManager.default.removeItem(at: directory)
      } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let database = try Database(directory: directory)
    let value = try await body(database)
    try await database.close()
    return value
  }

  @Test func installCreatesEveryTableAndIsRepeatable() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      try await HarmonySchema.install(into: catalog)
      try await HarmonySchema.install(into: catalog)
      for table in HarmonyTable.allCases {
        #expect(try await catalog.table(named: table.name) != nil)
      }
    }
  }

  @Test func existingPinsAreIndexedOnceAcrossOwnersAndPages() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      let conversations = try await catalog.create(HarmonyTable.conversations.schema)
      for owner in ["home", "work"] {
        for i in 0..<260 {
          var row = ConversationRecord(owner: owner, conversation: String(i), title: "Test", created: 1, updated: 1)
          if i.isMultiple(of: 100) || i < 4 { row.pinned = Int64(i + 1) }
          if i == 1 { row.archived = 5 }
          if i == 2 { row.temporary = .unpersonalized }
          if i == 3 { row.parent = "0" }
          try await catalog.insert(Document(encoding: row), into: conversations)
        }
      }
      let start = ContinuousClock.now
      try await HarmonySchema.install(into: catalog)
      print("Installed navigation indexes for 520 chats in \(start.duration(to: .now))")
      try await HarmonySchema.install(into: catalog)
      let pins = try #require(try await catalog.table(named: HarmonyTable.pinnedConversations.name))
      let entries = try await catalog.query(Query(table: pins))
      #expect(entries.count == 6)
      for owner in ["home", "work"] {
        #expect(entries.filter { $0["owner"] == .text(owner) }.count == 3)
      }
    }
  }

  @Test func installGivesExistingBotsPrivateThreadsWithoutStartingTurns() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      let bots = try await catalog.create(HarmonyTable.bots.schema)
      for owner in ["home", "work"] {
        let chat = BotRecord(owner: owner, bot: BotRecord.chatID, kind: .chat,
          name: owner, instructions: "", created: 1, updated: 1)
        let task = BotRecord(owner: owner, bot: "digest", kind: .agent,
          name: "Read", instructions: "Summarize", created: 2, updated: 2)
        try await catalog.insert(Document(encoding: chat), into: bots)
        try await catalog.insert(Document(encoding: task), into: bots)
      }
      try await HarmonySchema.install(into: catalog)
      try await HarmonySchema.install(into: catalog)
      let threads = try #require(try await catalog.table(named: HarmonyTable.conversations.name))
      let tasks = try #require(try await catalog.table(named: HarmonyTable.botTasks.name))
      for owner in ["home", "work"] {
        let conditions = [Condition.equals("owner", owner)]
        let conversations = try await catalog.query(Query(table: threads, conditions: conditions))
          .map { try $0.decode(ConversationRecord.self) }
        #expect(conversations.count == 2)
        #expect(conversations.allSatisfy { !$0.isListed && $0.runState == .idle })
        #expect(conversations.first { $0.kind == .chat }?.title == owner)
        let entries = try await catalog.query(Query(table: tasks, conditions: conditions))
        #expect(entries.count == 1)
        #expect(entries.first?["bot"] == .text("digest"))
      }
    }
  }

  @Test func installDropsTheBoxsOwnLoginTables() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      _ = try await catalog.create(TableSchema(
        name: "provider_logins",
        columns: [Column(name: "provider", type: .text), Column(name: "access", type: .text)],
        primaryKey: ["provider"]))
      try await HarmonySchema.install(into: catalog)
      #expect(try await catalog.table(named: "provider_logins") == nil)
      #expect(try await catalog.table(named: HarmonyTable.modelLogins.name) != nil)
    }
  }

  @Test func legacyMessagesReceiveBlocksWithoutLosingRows() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      let current = try HarmonyTable.messages.schema
      let previous = try TableSchema(
        name: current.name,
        columns: current.columns.filter { $0.name != "blocks" },
        primaryKey: current.primaryKey,
        indexes: current.indexes
      )
      let old = try await catalog.create(previous)
      let message = MessageRecord(
        owner: "u", conversation: "c", message: "m", parent: nil, role: .assistant,
        text: "preserve me", thinking: nil, parts: [], blocks: [], attachments: [],
        state: .sent, created: 1, updated: 2
      )
      let legacyDocument = try Document(encoding: message)
      try await catalog.insert(Document(legacyDocument.fields.filter { $0.name != "blocks" }), into: old)
      try await HarmonySchema.install(into: catalog)
      let migrated = try #require(try await catalog.table(named: "messages"))
      #expect(migrated.schema == current)
      let rows = try await catalog.query(Query(table: migrated))
      #expect(rows.count == 1)
      #expect(try rows.first?.decode(MessageRecord.self) == message)
      try await HarmonySchema.install(into: catalog)
    }
  }

  @Test func aRemovedOptionalColumnLeavesEveryRow() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      let current = try HarmonyTable.conversations.schema
      // Conversations once had an `activity` line.
      let previous = try TableSchema(
        name: current.name,
        columns: current.columns + [Column(name: "activity", type: .text, optional: true)],
        primaryKey: current.primaryKey,
        indexes: current.indexes
      )
      let old = try await catalog.create(previous)
      let conversation = ConversationRecord(owner: "u", conversation: "c", title: "Kept", created: 1, updated: 2)
      let stored = try Document(encoding: conversation)
      try await catalog.insert(Document(stored.fields + [DocumentField("activity", .text("Updating memory"))]), into: old)
      try await HarmonySchema.install(into: catalog)
      let migrated = try #require(try await catalog.table(named: current.name))
      #expect(migrated.schema == current)
      let rows = try await catalog.query(Query(table: migrated))
      #expect(rows.count == 1)
      #expect(rows.first?["activity"] == nil)
      #expect(try rows.first?.decode(ConversationRecord.self) == conversation)
    }
  }

  @Test func workspacesBecomeProjectsAndConversationsKeepTheirRows() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      let workspaces = try await catalog.create(try TableSchema(
        name: "workspaces",
        columns: [
          Column(name: "owner", type: .text), Column(name: "workspace", type: .text), Column(name: "kind", type: .text),
          Column(name: "title", type: .text), Column(name: "goal", type: .text, optional: true),
          Column(name: "summary", type: .text, optional: true), Column(name: "status", type: .text, optional: true),
          Column(name: "created", type: .number), Column(name: "updated", type: .number),
        ],
        primaryKey: ["owner", "workspace"]))
      for (workspace, kind, title, status) in [("w1", "personal", "Personal", "active"), ("w2", "project", "Harmony", "archived")] {
        try await catalog.insert(try Document([
          DocumentField("owner", .text("u")), DocumentField("workspace", .text(workspace)), DocumentField("kind", .text(kind)),
          DocumentField("title", .text(title)), DocumentField("goal", .text("")), DocumentField("summary", .text("The app")),
          DocumentField("status", .text(status)), DocumentField("created", .number(Number(Int64(1)))), DocumentField("updated", .number(Number(Int64(5)))),
        ]), into: workspaces)
      }
      let current = try HarmonyTable.conversations.schema
      let old = try await catalog.create(try TableSchema(
        name: current.name,
        columns: current.columns.filter { $0.name != "project" } + [Column(name: "workspace", type: .text)],
        primaryKey: current.primaryKey))
      for (conversation, workspace) in [("c1", "w1"), ("c2", "w2")] {
        let record = ConversationRecord(owner: "u", conversation: conversation, title: conversation, created: 1, updated: 2)
        let fields = try Document(encoding: record).fields.filter { $0.name != "project" }
        try await catalog.insert(try Document(fields + [DocumentField("workspace", .text(workspace))]), into: old)
      }

      try await HarmonySchema.install(into: catalog)
      #expect(try await catalog.table(named: "workspaces") == nil)
      let projects = try await catalog.query(Query(table: try #require(try await catalog.table(named: "projects"))))
        .map { try $0.decode(ProjectRecord.self) }
      #expect(projects == [ProjectRecord(owner: "u", project: "w2", title: "Harmony", description: "The app", archived: 5, created: 1, updated: 5)])
      let conversations = try await catalog.query(Query(table: try #require(try await catalog.table(named: "conversations"))))
        .map { try $0.decode(ConversationRecord.self) }
      #expect(conversations.map(\.conversation).sorted() == ["c1", "c2"])
      #expect(conversations.first { $0.conversation == "c1" }?.project == nil)
      #expect(conversations.first { $0.conversation == "c2" }?.project == "w2")
      try await HarmonySchema.install(into: catalog)
    }
  }

  @Test func everyTableStartsItsKeyWithTheOwnerExceptTheServerWideOnes() throws {
    let serverWide: Set<HarmonyTable> = [
      .providers, .plans, .defaultModels, .appCatalog, .accountIdentities, .publishers, .appFunctions,
    ]
    for table in HarmonyTable.allCases where !serverWide.contains(table) {
      #expect(try table.schema.primaryKey.first == "owner", "\(table.name)")
    }
  }

  @Test func newRecordsRoundTripThroughTheirTables() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      try await HarmonySchema.install(into: catalog)
      let message = MessageRecord(
        owner: "u", conversation: "c", message: "m", parent: nil, role: .assistant, text: "t", thinking: "k",
        parts: [MessagePart(call: "1", tool: "x", input: "{}", output: "o", state: .completed)],
        blocks: [MessageBlock(kind: .reasoning, text: "r", signature: "s", origin: "responses", fullReasoning: true), MessageBlock(kind: .call, call: "1")],
        attachments: [AttachmentRecord(attachment: "a", kind: .file, filename: "f", mimeType: "text/plain", size: 3, location: "files/u/a")],
        state: .sent, created: 1, updated: 2)
      let page = PageRecord(
        owner: "u", page: "p", title: "T",
        blocks: [PageBlock(id: "t", kind: .toggle, text: "More", open: .on, children: [PageBlock(id: "c", kind: .todo, text: "Do", checked: .off)])],
        order: 0.1, project: "w", version: 3, changedBy: "notes", created: 1, updated: 2)
      let bot = BotRecord(owner: "u", bot: "b", kind: .agent, name: "Daily brief",
                          instructions: "Summarize my notes", enabled: false, created: 1, updated: 2)
      let profile = MemoryDocumentRecord(
        owner: "u", document: "Profile", version: 3, conversationInstructions: "Keep replies concise.")
      for (name, document) in [
        (HarmonyTable.bots, try Document(encoding: bot)),
        (HarmonyTable.memoryDocuments, try Document(encoding: profile)),
        (HarmonyTable.messages, try Document(encoding: message)),
        (HarmonyTable.pages, try Document(encoding: page)),
      ] {
        let table = try #require(try await catalog.table(named: name.name))
        try await catalog.replace(document, in: table)
        let rows = try await catalog.query(Query(table: table))
        #expect(rows.count == 1)
        if name == .messages { #expect(try rows[0].decode(MessageRecord.self) == message) }
        if name == .pages { #expect(try rows[0].decode(PageRecord.self) == page) }
        if name == .bots { #expect(try rows[0].decode(BotRecord.self) == bot) }
        if name == .memoryDocuments { #expect(try rows[0].decode(MemoryDocumentRecord.self) == profile) }
      }
    }
  }
}
