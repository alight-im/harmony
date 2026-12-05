import AlightPaperKit
import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// The queries and mutations of the Library, project, memory and Work folder pages.
@Suite("Library and memory data")
struct LibraryDataTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("editing the profile and a page counts versions and numbers the history", .timeLimit(.minutes(1)))
  func memoryEdits() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(MemoryPageRecord(owner: "ada", page: "trips", title: "Trips", summary: "s", content: "old", created: Self.at, updated: Self.at))
    }
    let (documentQuery, first) = try await harness.subscribe(replica, .memoryDocument)
    #expect(first == .null)
    let (historyQuery, _) = try await harness.subscribe(replica, .memoryHistory)

    let save = try await replica.mutate(name: HarmonyMutationName.memoryDocumentSave.rawValue, arguments: try ValueEncoder().encode(
      MemoryDocumentSave(document: "# Ada", at: Self.at + 1)))
    let page = try await replica.mutate(name: HarmonyMutationName.memoryPageSave.rawValue, arguments: try ValueEncoder().encode(
      MemoryPageSave(page: "trips", content: "new", at: Self.at + 2)))
    let missing = try await replica.mutate(name: HarmonyMutationName.memoryPageSave.rawValue, arguments: try ValueEncoder().encode(
      MemoryPageSave(page: "nope", content: "x", at: Self.at + 3)))
    let events = try await harness.sync(replica)

    guard case .value? = SyncHarness.outcome(save, in: events), case .value? = SyncHarness.outcome(page, in: events) else {
      Issue.record("edits refused")
      return
    }
    #expect(SyncHarness.outcome(missing, in: events) == .failure("no such memory page"))
    let document = try ValueDecoder().decode(MemoryDocumentRecord.self, from: try #require(SyncHarness.latest(documentQuery, in: events)))
    #expect(document.document == "# Ada")
    #expect(document.version == 1)
    #expect(document.manualEdited == Self.at + 1)
    let history = try ValueDecoder().decode([MemoryHistoryRecord].self, from: try #require(SyncHarness.latest(historyQuery, in: events)))
    #expect(history.map(\.entry) == [1, 0])
    #expect(history.map(\.kind) == ["page", "profile"])
    #expect(history.first?.title == "Trips")
    await harness.close()
  }


  @Test("editing how to talk with you keeps the profile, and editing the profile keeps it", .timeLimit(.minutes(1)))
  func conversationInstructionEdits() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      try await HarmonyRows(run).save(MemoryDocumentRecord(
        owner: "ada", document: "# Ada", version: 3, conversationInstructions: "- Be brief."))
    }
    let encoder = ValueEncoder()
    _ = try await replica.mutate(
      name: HarmonyMutationName.conversationInstructionsSave.rawValue,
      arguments: try encoder.encode(ConversationInstructionsSave(instructions: "- Be brief.\n- No emoji.", at: Self.at)))
    _ = try await replica.mutate(
      name: HarmonyMutationName.memoryDocumentSave.rawValue,
      arguments: try encoder.encode(MemoryDocumentSave(document: "# Ada L.", at: Self.at + 1)))
    let long = try await replica.mutate(
      name: HarmonyMutationName.conversationInstructionsSave.rawValue,
      arguments: try encoder.encode(ConversationInstructionsSave(
        instructions: String(repeating: "a", count: ConversationInstructions.limit + 1), at: Self.at + 2)))
    let events = try await harness.sync(replica)

    guard case .failure? = SyncHarness.outcome(long, in: events) else {
      Issue.record("instructions over the limit were saved")
      return
    }
    let (stored, history) = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      return (try await rows.find(MemoryDocumentRecord.Key(owner: "ada")), try await rows.all(MemoryHistoryRecord.self))
    }
    #expect(stored?.document == "# Ada L.")
    #expect(stored?.conversationInstructions == "- Be brief.\n- No emoji.")
    #expect(stored?.version == 5)
    let edit = history.first(where: \.isInstructions)
    let entry = try #require(edit)
    #expect(entry.changes == "Added: - No emoji.")
    await harness.close()
  }

  @Test("the Bot's list takes dated entries once, ticks them off, stays small and cannot be deleted", .timeLimit(.minutes(1)))
  func botWatchList() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    func change(add: [String] = [], done: [String] = []) async throws -> String {
      try await harness.server.change { run in
        try await BotWatchList.apply(.init(owner: "ada", add: add, done: done, at: Self.at), rows: HarmonyRows(run))
      }
    }
    #expect(try await change(add: ["Devin on iPhone"]) == "", "an account without a Bot keeps no list")
    try await harness.server.change { run in
      try await HarmonyRows(run).save(BotRecord(
        owner: "ada", bot: BotRecord.chatID, kind: .chat, name: "Dot", instructions: "", created: 1, updated: 1))
    }
    let list = try await change(add: ["- Devin on iPhone: tell them when it ships", "Zelda concert in Paris"])
    #expect(list == "- 2025-11-13: Devin on iPhone: tell them when it ships\n- 2025-11-13: Zelda concert in Paris")
    #expect(try await change(add: ["zelda concert in paris"]) == list)
    #expect(try await change(done: ["Devin on iPhone"]) == "- 2025-11-13: Zelda concert in Paris")

    let many = try await change(add: (0..<80).map { "Entry number \($0) of many" })
    #expect(many.split(separator: "\n").count == BotWatchList.mostEntries)
    #expect(many.hasSuffix("Entry number 79 of many") && !many.contains("Zelda"))

    let deletion = try await replica.mutate(
      name: HarmonyMutationName.memoryPageDelete.rawValue,
      arguments: try ValueEncoder().encode(MemoryPageTarget(page: BotWatchList.pageID, at: Self.at)))
    guard case .failure? = SyncHarness.outcome(deletion, in: try await harness.sync(replica)) else {
      Issue.record("the Bot's list was deleted")
      return
    }
    #expect(BotMutations.checkInText(watching: list, at: Self.at).contains("Devin on iPhone"))
    await harness.close()
  }

  @Test("older preference saves preserve newer settings, which can still be turned off", .timeLimit(.minutes(1)))
  func preferenceSaveKeepsPersonality() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      try await HarmonyRows(run).save(PreferencesRecord(
        owner: "ada", personality: .professional, updated: Self.at, autoSyncWorkspaces: true))
    }

    let save = try await replica.mutate(name: HarmonyMutationName.preferencesSave.rawValue, arguments: try ValueEncoder().encode(
      PreferencesSave(profile: "Use precise answers.", at: Self.at + 1)))
    let events = try await harness.sync(replica)

    guard case .value? = SyncHarness.outcome(save, in: events) else {
      Issue.record("preferences save refused")
      return
    }
    let stored = try await harness.server.change { run in
      try await HarmonyRows(run).find(PreferencesRecord.Key(owner: "ada"))
    }
    #expect(stored?.personality == .professional)
    #expect(stored?.profile == "Use precise answers.")
    #expect(stored?.autoSyncWorkspaces == true)
    let disabled = try await replica.mutate(
      name: HarmonyMutationName.preferencesSave.rawValue,
      arguments: try ValueEncoder().encode(PreferencesSave(at: Self.at + 2, autoSyncWorkspaces: false)))
    #expect(SyncHarness.outcome(disabled, in: try await harness.sync(replica)) != nil)
    let after = try await harness.server.change { run in
      try await HarmonyRows(run).find(PreferencesRecord.Key(owner: "ada"))
    }
    #expect(after?.autoSyncWorkspaces == false)
    await harness.close()
  }

  @Test("pages and artifacts need a real project, and the project lists them", .timeLimit(.minutes(1)))
  func projectItems() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await SendTests.createProject(replica, harness)
    let (pagesQuery, _) = try await harness.subscribe(replica, .pages)
    let (itemsQuery, _) = try await harness.subscribe(replica, .projectItems, try ValueEncoder().encode(ProjectItemsQuery(project: "p1")))

    let orphan = try await replica.mutate(name: HarmonyMutationName.pageSave.rawValue, arguments: try ValueEncoder().encode(
      PageSave(page: "p0", title: "Lost", project: "nowhere", at: Self.at)))
    let second = try await replica.mutate(name: HarmonyMutationName.pageSave.rawValue, arguments: try ValueEncoder().encode(
      PageSave(page: "g2", title: "Second", order: 2, project: "p1", at: Self.at)))
    _ = try await replica.mutate(name: HarmonyMutationName.pageSave.rawValue, arguments: try ValueEncoder().encode(
      PageSave(page: "g1", title: "First", order: 1, at: Self.at)))
    _ = try await replica.mutate(name: HarmonyMutationName.artifactSave.rawValue, arguments: try ValueEncoder().encode(
      ArtifactSave(artifact: "a1", type: .markdown, title: "Plan", content: "# Plan", project: "p1", at: Self.at)))
    let events = try await harness.sync(replica)

    #expect(SyncHarness.outcome(orphan, in: events) == .failure("no such project"))
    guard case .value? = SyncHarness.outcome(second, in: events) else {
      Issue.record("page refused")
      return
    }
    let pages = try ValueDecoder().decode([PageRecord].self, from: try #require(SyncHarness.latest(pagesQuery, in: events)))
    #expect(pages.map(\.page) == ["g1", "g2"])
    let items = try ValueDecoder().decode(ProjectItems.self, from: try #require(SyncHarness.latest(itemsQuery, in: events)))
    #expect(items.pages.map(\.page) == ["g2"])
    #expect(items.artifacts.map(\.artifact) == ["a1"])

    // Deleting the project keeps its items, out of any project.
    _ = try await replica.mutate(name: HarmonyMutationName.projectDelete.rawValue, arguments: try ValueEncoder().encode(
      ProjectTarget(project: "p1")))
    let after = try await harness.sync(replica)
    let kept = try ValueDecoder().decode([PageRecord].self, from: try #require(SyncHarness.latest(pagesQuery, in: after)))
    #expect(kept.map(\.page) == ["g1", "g2"])
    #expect(kept.allSatisfy { $0.project == nil })
    let artifact = try await harness.server.change { run in
      try await HarmonyRows(run).find(ArtifactRecord.Key(owner: "ada", artifact: "a1"))
    }
    #expect(artifact?.project == nil)
    await harness.close()
  }

  @Test("another account sees none of the owner's files, memories or folders", .timeLimit(.minutes(1)))
  func ownerIsolation() async throws {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(FileRecord(owner: "ada", file: "f1", filename: "a.txt", mimeType: "text/plain", size: 1, created: Self.at))
      try await rows.save(MemoryRecord(owner: "ada", memory: "m1", text: "likes tea", created: Self.at))
      try await rows.save(WorkFolderRecord(owner: "ada", folder: "d1", path: "/work"))
      try await rows.save(AppDataRecord(owner: "ada", app: "notion", key: "draft", value: Data([1, 2, 3]), updated: Self.at))
      try await rows.save(AppDataRecord(owner: "ada", app: "calendar", key: "draft", value: Data([4, 5, 6]), updated: Self.at))
    }
    let ada = try await harness.replica("ada")
    let bob = try await harness.replica("bob")
    for name in [HarmonyQueryName.files, .memories, .workFolders] {
      let (_, mine) = try await harness.subscribe(ada, name)
      let (_, theirs) = try await harness.subscribe(bob, name)
      guard case .list(let own)? = mine, case .list(let other)? = theirs else {
        Issue.record("\(name) did not answer a list")
        continue
      }
      #expect(own.count == 1)
      #expect(other.isEmpty)
    }

    let notion = try ValueEncoder().encode(AppDataQuery(app: "notion"))
    let calendar = try ValueEncoder().encode(AppDataQuery(app: "calendar"))
    let (_, adaNotion) = try await harness.subscribe(ada, .appData, notion)
    let (_, bobNotion) = try await harness.subscribe(bob, .appData, notion)
    let (_, adaCalendar) = try await harness.subscribe(ada, .appData, calendar)
    let notionRows = try ValueDecoder().decode([AppDataRecord].self, from: try #require(adaNotion))
    let bobRows = try ValueDecoder().decode([AppDataRecord].self, from: try #require(bobNotion))
    let calendarRows = try ValueDecoder().decode([AppDataRecord].self, from: try #require(adaCalendar))
    #expect(notionRows.map(\.dataKey) == ["draft"])
    #expect(notionRows.first?.value == Data([1, 2, 3]))
    #expect(bobRows.isEmpty)
    #expect(calendarRows.first?.value == Data([4, 5, 6]))
    await harness.close()
  }

  @Test("app data can be saved and deleted through KwiftDB mutations", .timeLimit(.minutes(1)))
  func appDataMutations() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let (query, initial) = try await harness.subscribe(replica, .appData, try ValueEncoder().encode(AppDataQuery(app: "notion")))
    #expect(try ValueDecoder().decode([AppDataRecord].self, from: try #require(initial)).isEmpty)

    let save = try await replica.mutate(name: HarmonyMutationName.appDataSave.rawValue, arguments: try ValueEncoder().encode(
      AppDataSave(app: "notion", key: "draft", value: Data([1, 2, 3]), at: Self.at)))
    let saved = try await harness.sync(replica)
    guard case .value? = SyncHarness.outcome(save, in: saved) else {
      Issue.record("app data save was refused")
      return
    }
    let row = try ValueDecoder().decode([AppDataRecord].self, from: try #require(SyncHarness.latest(query, in: saved)))
    #expect(row.first?.value == Data([1, 2, 3]))

    let delete = try await replica.mutate(name: HarmonyMutationName.appDataDelete.rawValue, arguments: try ValueEncoder().encode(
      AppDataTarget(app: "notion", key: "draft")))
    let deleted = try await harness.sync(replica)
    guard case .value? = SyncHarness.outcome(delete, in: deleted) else {
      Issue.record("app data delete was refused")
      return
    }
    #expect(try ValueDecoder().decode([AppDataRecord].self, from: try #require(SyncHarness.latest(query, in: deleted))).isEmpty)
    await harness.close()
  }
}
