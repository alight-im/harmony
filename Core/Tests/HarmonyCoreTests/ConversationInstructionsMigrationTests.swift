import HarmonyCore
import KwiftDB
import Testing

extension SchemaTests {
  @Test("Migration 35 preserves personal and work profiles when adding conversation instructions")
  func conversationInstructionsMigration() async throws {
    try await withDatabase { database in
      let catalog = await database.tables()
      let current = try HarmonyTable.memoryDocuments.schema
      let before = try TableSchema(
        name: current.name, columns: current.columns.filter { $0.name != "conversationInstructions" },
        primaryKey: current.primaryKey, indexes: current.indexes)
      #expect(before.columns.count == current.columns.count - 1)
      let table = try await catalog.create(before)
      var profile = MemoryDocumentRecord(owner: "ada", document: "Profile", version: 7, work: "Work", workVersion: 2)
      let row = try Document(Document(encoding: profile).fields.filter { $0.name != "conversationInstructions" })
      try await catalog.insert(row, into: table)

      let migration = try #require(HarmonyMigrations.all.first { $0.id == 35 })
      _ = try await migration.apply(to: database) { _ in }
      try await migration.verify(database)
      let after = try #require(try await catalog.table(named: current.name))
      #expect(after.schema == current)
      #expect(try await catalog.query(Query(table: after)) == [row])

      profile.conversationInstructions = "Keep replies concise."
      profile.version += 1
      try await catalog.replace(Document(encoding: profile), in: after)
      let rows = try await catalog.query(Query(table: after))
      #expect(try rows.first?.decode(MemoryDocumentRecord.self) == profile)
    }
  }
}
