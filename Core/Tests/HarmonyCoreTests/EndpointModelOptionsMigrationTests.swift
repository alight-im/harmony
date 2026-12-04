import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Migration 34: endpoints gain what a person chooses for single models.
@Suite("Endpoint model options migration")
struct EndpointModelOptionsMigrationTests {
  @Test("a stored endpoint keeps its row and takes the new columns")
  func migrates() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "migration-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let row = try Document([
      DocumentField("owner", .text("ada")), DocumentField("device", .text("studio")),
      DocumentField("endpoint", .text("one")), DocumentField("name", .text("Studio")),
      DocumentField("address", .text("http://127.0.0.1:1/v1")), DocumentField("served", .list([.text("system")])),
      DocumentField("created", .number(Number(Int64(1)))), DocumentField("updated", .number(Number(Int64(1)))),
    ])
    let database = try Database(directory: directory)
    let catalog = await database.tables()
    let current = try HarmonyTable.modelEndpoints.schema
    let before = try TableSchema(
      name: current.name, columns: current.columns.filter { !["setContexts", "lightModels"].contains($0.name) },
      primaryKey: current.primaryKey, indexes: current.indexes)
    #expect(before.columns.count == current.columns.count - 2)
    try await catalog.insert(row, into: try await catalog.create(before))
    let migration = try #require(HarmonyMigrations.all.first { $0.id == 34 })
    _ = try await migration.apply(to: database) { _ in }
    try await migration.verify(database)

    let after = try #require(try await database.tables().table(named: current.name))
    #expect(after.schema == current)
    #expect(try await database.tables().query(Query(table: after)) == [row])
    try await database.close()
  }
}
