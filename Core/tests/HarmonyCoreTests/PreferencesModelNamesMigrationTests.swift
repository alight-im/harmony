import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 2 renames `titleFallbackModel` and `memoryModel` in
/// `preferences` and carries every row across.
@Suite("Preferences model names migration")
struct PreferencesModelNamesMigrationTests {
  static let old = ["fallbackModel": "titleFallbackModel", "backgroundModel": "memoryModel"]

  @Test func rowsKeepTheirModelsUnderTheNewNames() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "harmony-prefs-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("could not remove \(directory.path): \(error)") }
    }
    // A database from before the rename.
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let current = try HarmonyColumns.preferences
    let oldSchema = try TableSchema(
      name: current.name,
      columns: current.columns.map { Column(name: Self.old[$0.name] ?? $0.name, type: $0.type, optional: $0.optional) },
      primaryKey: current.primaryKey)
    let table = try await catalog.create(oldSchema)
    let route: Value = .document(try Document([DocumentField("provider", .text("openai")), DocumentField("model", .text("gpt-6-luna"))]))
    let fallback: Value = .document(try Document([DocumentField("provider", .text("anthropic")), DocumentField("model", .text("claude-fable"))]))
    try await catalog.insert(try Document([
      DocumentField("owner", .text("u")), DocumentField("favorites", .list([])),
      DocumentField("titleFallbackModel", fallback), DocumentField("memoryModel", route),
      DocumentField("profile", .text("Likes tea")), DocumentField("updated", .number(Number(Int64(7)))),
    ]), into: table)
    try await database.close()

    let migrated = try await HarmonyMigrations.migrator(dataDirectory: directory).open { _ in }
    let read = try await migrated.runRecorded { run in
      try await HarmonyRows(run).find(PreferencesRecord.Key(owner: "u"))
    }
    let preferences: PreferencesRecord?
    switch read.outcome {
    case .success(let found): preferences = found
    case .failure(let error): throw error
    }
    #expect(preferences?.backgroundModel == ModelRoute(provider: "openai", model: "gpt-6-luna"))
    #expect(preferences?.fallbackModel == ModelRoute(provider: "anthropic", model: "claude-fable"))
    #expect(preferences?.profile == "Likes tea")
    let schema = try #require(try await migrated.tables().table(named: "preferences")).schema
    #expect(schema == current)
    try await migrated.close()

    let status = try await HarmonyMigrations.migrator(dataDirectory: directory).status()
    #expect(status.applied.map(\.id) == HarmonyMigrations.all.map(\.id))
  }
}
