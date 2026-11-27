import HarmonyCore
import Testing

@testable import HarmonyMigration

@Suite("Import: projects, pages and settings")
struct ImportProjectTests {
  private let owner = V1Fixture.owner

  @Test func projectsAreProjectsExceptWorkAndLocal() async throws {
    try await ImportedWorld.with { world in
      try await world.rows { rows in
        #expect(try await rows.find(ProjectRecord.Key(owner: owner, project: V1Fixture.local)) == nil)
        #expect(try await rows.find(ProjectRecord.Key(owner: owner, project: V1Fixture.work)) == nil)
        let research = try #require(try await rows.find(ProjectRecord.Key(owner: owner, project: V1Fixture.research)))
        #expect(research.title == "Research")
        #expect(research.description == "Find out why the sky is blue.")
        #expect(research.archived == 200)
        #expect(research.updated == 200)
        #expect(try await rows.find(ProjectRecord.Key(owner: owner, project: V1Fixture.retired)) == nil)
        #expect(try await rows.count(.projects) == 1)
      }
    }
  }

  @Test func pagesGetTypedBlocksAndKeepTheirV1JSON() async throws {
    try await ImportedWorld.with { world in
      try await world.rows { rows in
        let notes = try #require(try await rows.find(PageRecord.Key(owner: owner, page: "p-1")))
        #expect(notes.blocks == [PageBlock(id: "v1-1", kind: .text, text: "Rayleigh")])
        #expect(notes.legacyBlocks == "[{\"type\":\"p\",\"text\":\"Rayleigh\"}]")
        #expect(notes.order == 1.5)
        #expect(notes.parent == nil)
        #expect(notes.icon == "book")
        #expect(notes.section == nil)
        #expect(notes.project == V1Fixture.research)
        let draft = try #require(try await rows.find(PageRecord.Key(owner: owner, page: "p-2")))
        #expect(draft.parent == "p-1")
        #expect(draft.icon == nil)
        #expect(try await rows.find(PageRecord.Key(owner: owner, page: "p-3")) == nil)
      }
    }
  }

  @Test func personalRoutesAndFolders() async throws {
    try await ImportedWorld.with { world in
      try await world.rows { rows in
        let preferences = try #require(try await rows.find(PreferencesRecord.Key(owner: owner)))
        #expect(preferences.titleModel == ModelRoute(provider: "openai", model: "gpt-title"))
        #expect(preferences.backgroundModel?.model == "gpt-memory")
        #expect(preferences.fallbackModel == nil)
        let first = try #require(try await rows.find(WorkFolderRecord.Key(owner: owner, folder: "wf-1")))
        #expect(first.path == "/srv/app" && first.device == nil)
        let second = try #require(try await rows.find(WorkFolderRecord.Key(owner: owner, folder: "wf-2")))
        #expect(second.device == "laptop")
        #expect(try await rows.count(.workFolders) == 2)
      }
      let skipped = world.summary.issues.filter { $0.severity == .skipped }.map(\.location)
      #expect(skipped.contains("\(owner)/settings/state.\(V1Fixture.research)"))
      #expect(skipped.contains("\(owner)/settings/route.chat.\(V1Fixture.research)"))
    }
  }

  @Test func preferencesComeFromSettings() async throws {
    try await ImportedWorld.with { world in
      try await world.rows { rows in
        let preferences = try #require(try await rows.find(PreferencesRecord.Key(owner: owner)))
        #expect(preferences.profile == "Answer briefly." && preferences.updated == 90)
        #expect(preferences.homeModel == ModelRoute(provider: "anthropic", model: "claude-home"))
        #expect(preferences.homeThinking == "medium")
                #expect(
          preferences.favorites == [
            FavoriteModel(route: ModelRoute(provider: "anthropic", model: "claude-x"), thinking: "high", subtitle: "Daily"),
            FavoriteModel(route: ModelRoute(provider: "gateway", model: "codex:gpt-9")),
          ])
        let other = try #require(try await rows.find(PreferencesRecord.Key(owner: V1Fixture.other)))
        #expect(other.profile == "Be kind.")
      }
      #expect(world.summary.counts["skipped.stray-favorite-presets"] == 1)
    }
  }

  @Test func accountsPlansAndDefaultModels() async throws {
    try await ImportedWorld.with { world in
      try await world.rows { rows in
        let account = try #require(try await rows.find(AccountRecord.Key(owner: V1Fixture.other)))
        #expect(account.tier == "pro")
        #expect(account.grants == ["com.harmony.ai.web_search", "com.harmony.ai.voice_input"])
        #expect(account.revokes == ["com.harmony.ai.work_mode"])
        #expect(account.boost == 150 && account.created == 6 && account.blocked && account.enforce)
        #expect(account.usage == AccountUsage(fiveHourStart: 1000, fiveHourUsed: 250_000, weeklyStart: 900, weeklyUsed: 700_000))
        #expect(account.spend == AccountSpend(monthStart: 800, monthUsed: 5, total: 99))
        let owner = try #require(try await rows.find(AccountRecord.Key(owner: owner)))
        #expect(owner.tier == "owner" && owner.usage == nil && owner.spend == nil && !owner.blocked)
        #expect(try await rows.count(.accounts) == 2)

        let plan = try #require(try await rows.find(PlanRecord.Key(plan: "pro")))
        #expect(plan.name == "Pro+" && plan.fiveHour == 111 && plan.weekly == 222 && plan.storage == 5000)
        #expect(plan.entitlements == ["com.harmony.ai.web_search"])
        #expect(try await rows.count(.plans) == 1)

        #expect(try await rows.find(DefaultModelRecord.Key(scope: "default"))?.route == ModelRoute(provider: "openai", model: "gpt-default"))
        #expect(try await rows.find(DefaultModelRecord.Key(scope: "owner"))?.route.model == "claude-owner")
        #expect(try await rows.find(DefaultModelRecord.Key(scope: "background.pro"))?.route.model == "gpt-bg")
      }
    }
  }

  @Test func memoryIsCapturedFaithfully() async throws {
    try await ImportedWorld.with { world in
      try await world.rows { rows in
        let tea = try #require(try await rows.find(MemoryRecord.Key(owner: owner, memory: "mem-1")))
        #expect(tea == MemoryRecord(owner: owner, memory: "mem-1", text: "Likes tea", reason: "said so", source: "manual", durability: "long_term", created: 50))
        let oslo = try #require(try await rows.find(MemoryRecord.Key(owner: owner, memory: "mem-2")))
        #expect(oslo.durability == nil && oslo.source == V1Fixture.branching && oslo.reason == "")
        #expect(try await rows.count(.memories) == 2)
        let page = try #require(try await rows.find(MemoryPageRecord.Key(owner: owner, page: "garden")))
        #expect(page.content == "Tomatoes\nand beans." && page.summary == "Plants" && page.created == 54 && page.updated == 55)
        let document = try #require(try await rows.find(MemoryDocumentRecord.Key(owner: owner)))
        #expect(document.document == "# Profile\nLikes tea." && document.version == 2)
        #expect(document.manualEdited == 70 && document.updated == 71)
        #expect(document.backfill == MemoryBackfill(status: "completed", processed: 12, added: 3, error: nil, updated: 80))
        let first = try #require(try await rows.find(MemoryHistoryRecord.Key(owner: owner, entry: 0)))
        #expect(first.kind == "profile" && first.title == nil && first.detail == "Edited the document by hand.")
        let second = try #require(try await rows.find(MemoryHistoryRecord.Key(owner: owner, entry: 1)))
        #expect(second.title == "Garden" && second.at == 62)
        #expect(try await rows.count(.memoryHistory) == 2)
      }
    }
  }
}
