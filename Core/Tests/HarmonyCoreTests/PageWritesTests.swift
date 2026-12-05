import AlightPaperKit
import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// `harmony-page-save` keeps the page rules, counts versions and refuses a
/// stale write (docs/PAGES.md, Operations).
@Suite("Page writes")
struct PageWritesTests {
  static let at: Int64 = 1_790_000_000_000

  static func save(_ replica: Replica, _ save: PageSave) async throws -> Number {
    try await replica.mutate(name: HarmonyMutationName.pageSave.rawValue, arguments: try ValueEncoder().encode(save))
  }

  @Test("versions count up, a stale version is refused, legacy JSON goes once blocks change", .timeLimit(.minutes(1)))
  func versions() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      try await HarmonyRows(run).save(PageRecord(
        owner: "ada", page: "p", title: "Old", blocks: [PageBlock(id: "v1-1", kind: .text, text: "x")],
        legacyBlocks: "[{\"text\":\"x\"}]", created: Self.at, updated: Self.at))
    }
    let renamed = try await Self.save(replica, PageSave(
      page: "p", title: "Renamed", blocks: [PageBlock(id: "v1-1", kind: .text, text: "x")], expectedVersion: 1, at: Self.at + 1))
    let stale = try await Self.save(replica, PageSave(page: "p", title: "Stale", expectedVersion: 1, at: Self.at + 2))
    let broken = try await Self.save(replica, PageSave(
      page: "p", title: "Broken", blocks: [PageBlock(id: "d", kind: .divider, text: "no")], at: Self.at + 3))
    var events = try await harness.sync(replica)
    guard case .value? = SyncHarness.outcome(renamed, in: events) else {
      Issue.record("the rename was refused")
      return
    }
    #expect(SyncHarness.outcome(stale, in: events) == .failure(
      "The page changed since you read it (version 1, now 2). Read it again."))
    #expect(SyncHarness.outcome(broken, in: events) == .failure("block \"d\" (divider) has no text"))
    var stored = try await harness.server.change { run in try await HarmonyRows(run).find(PageRecord.Key(owner: "ada", page: "p")) }
    #expect(stored?.version == 2 && stored?.title == "Renamed")
    #expect(stored?.legacyBlocks != nil)

    let edited = try await Self.save(replica, PageSave(
      page: "p", title: "Renamed", blocks: [PageBlock(id: "n", kind: .text, text: "new")], app: "notes", at: Self.at + 4))
    events = try await harness.sync(replica)
    guard case .value? = SyncHarness.outcome(edited, in: events) else {
      Issue.record("the edit was refused")
      return
    }
    stored = try await harness.server.change { run in try await HarmonyRows(run).find(PageRecord.Key(owner: "ada", page: "p")) }
    #expect(stored?.version == 3 && stored?.changedBy == "notes" && stored?.legacyBlocks == nil)
    #expect(stored?.created == Self.at && stored?.updated == Self.at + 4)
    await harness.close()
  }
}
