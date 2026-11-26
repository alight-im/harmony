import Foundation
import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyMigration

@Suite("Migration runs")
struct MigrationRunTests {
  /// Every file under `directory`, by relative path, with its bytes.
  private func snapshot(_ directory: URL) throws -> [String: Data] {
    var found: [String: Data] = [:]
    let base = directory.standardizedFileURL.path
    let walker = try #require(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]))
    for case let url as URL in walker {
      guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
      found[String(url.standardizedFileURL.path.dropFirst(base.count))] = try Data(contentsOf: url)
    }
    return found
  }

  @Test func theSourceIsNeverChanged() async throws {
    try await ImportedWorld.with { world in
      let before = try snapshot(world.fixture.root)
      try await Migrator.importStores(world.options)
      try await Migrator.verify(world.options)
      #expect(try snapshot(world.fixture.root) == before)
      // A torn tail stays torn: V1's own opener would have cut it off.
      let index = try #require(before["/store/conversations.kten"])
      #expect(index.suffix(7) == Data("0000000".utf8))
    }
  }

  @Test func importingAgainChangesNothing() async throws {
    try await ImportedWorld.with { world in
      let before = try await world.rows { rows in
        [try await rows.count(.messages), try await rows.count(.conversations), try await rows.count(.files), try await rows.count(.memories)]
      }
      let again = try await Migrator.importStores(world.options)
      let after = try await world.rows { rows in
        [try await rows.count(.messages), try await rows.count(.conversations), try await rows.count(.files), try await rows.count(.memories)]
      }
      #expect(after == before)
      #expect(again.counts["blobs.already-stored"] == 3)
      #expect(again.counts["messages"] == world.summary.counts["messages"])
    }
  }

  @Test func verifyPassesAfterAnImport() async throws {
    try await ImportedWorld.with { world in
      let verified = try await Migrator.verify(world.options)
      #expect(verified.counts["mismatches"] == nil)
      #expect(!verified.hasMismatch)
      #expect(verified.counts["verified.messages"] == 16)
      #expect(verified.counts["verified.blobs"] == 3)
      #expect(verified.counts["verified.blob-bytes-compared"] == 3)
      #expect(verified.counts["v2-rows.messages"] == 16)
      #expect(verified.counts["v2-rows.conversations"] == 5)
    }
  }

  @Test func verifyFindsAChangedRow() async throws {
    try await ImportedWorld.with { world in
      var record = try await world.conversation(V1Fixture.tools)
      record.title = "Tampered"
      try await world.rows { try await $0.save(record) }
      let verified = try await Migrator.verify(world.options)
      #expect(verified.counts["mismatches"] == 1)
      let issue = try #require(verified.issues.first { $0.severity == .mismatch })
      #expect(issue.detail.contains("title"))
      #expect(verified.hasMismatch)
    }
  }

  @Test func verifyFindsAnExtraRow() async throws {
    try await ImportedWorld.with { world in
      let extra = MemoryRecord(owner: V1Fixture.owner, memory: "extra", text: "Not in V1", created: 1)
      try await world.rows { try await $0.save(extra) }
      let verified = try await Migrator.verify(world.options)
      #expect(verified.issues.contains { $0.severity == .mismatch && $0.location == "memories" && $0.detail.contains("3 rows") })
    }
  }

  @Test func verifyFindsAMissingRow() async throws {
    try await ImportedWorld.with { world in
      let database = try Database(directory: world.options.dataDirectory)
      let catalog = await database.tables()
      let table = try #require(try await catalog.table(named: HarmonyTable.messages.name))
      try await catalog.delete(table, primaryKey: MessageRecord.Key(owner: V1Fixture.owner, conversation: V1Fixture.tools, message: "tool-a2").values)
      try await database.close()
      let verified = try await Migrator.verify(world.options)
      #expect(verified.issues.contains { $0.severity == .mismatch && $0.detail == "row is missing from the V2 database" })
      #expect(verified.issues.contains { $0.severity == .mismatch && $0.location == "messages" && $0.detail.contains("15 rows") })
    }
  }

  @Test func verifyFindsAMissingOrChangedBlob() async throws {
    try await ImportedWorld.with { world in
      let store = try world.files
      try await store.delete(FileKey("files/\(V1Fixture.owner)/\(V1Fixture.derived)"))
      try await store.put(SourceFileChunks(url: world.fixture.store.appending(path: "files/\(V1Fixture.libraryText)")), forKey: FileKey("files/\(V1Fixture.owner)/\(V1Fixture.uploaded)"))
      let verified = try await Migrator.verify(world.options)
      let details = verified.issues.filter { $0.severity == .mismatch }.map(\.detail)
      #expect(details.contains { $0.contains("missing from the file store") })
      #expect(details.contains { $0.contains("bytes in the file store") })
    }
  }

  @Test func verifyComparesBytesOfASampleOfBlobs() async throws {
    try await ImportedWorld.with { world in
      // Same size, different bytes: only the byte comparison notices.
      let key = try FileKey("files/\(V1Fixture.owner)/\(V1Fixture.derived)")
      try await world.files.put(SourceFileChunks(url: world.fixture.store.appending(path: "files/\(V1Fixture.derived)")), forKey: key)
      var changed = V1Fixture.derivedBytes
      changed[0] ^= 0xFF
      let url = world.directory.appending(path: "changed")
      try changed.write(to: url)
      try await world.files.put(SourceFileChunks(url: url), forKey: key)
      let verified = try await Migrator.verify(world.options)
      #expect(verified.issues.contains { $0.severity == .mismatch && $0.detail == "blob bytes differ from the source" })
    }
  }

  @Test func aUsersStoreForTheOwnerIsALeftoverAndIsSkipped() async throws {
    try await withTemporaryDirectory { directory in
      let fixture = try V1Fixture(at: directory.appending(path: ".harmony", directoryHint: .isDirectory))
      let leftover = fixture.root.appending(path: "users/\(V1Fixture.owner)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
      let preferences = LegacyText.setting(
        "preferences", LegacyText.object("Preferences", ["content": LegacyText.quote("Stale."), "updated": "1"]))
      try Data(preferences.utf8).write(to: leftover.appending(path: "settings.kten"))
      let options = MigrationOptions(
        source: fixture.root,
        owner: V1Fixture.owner,
        dataDirectory: directory.appending(path: "v2/data", directoryHint: .isDirectory),
        filesDirectory: directory.appending(path: "v2/files", directoryHint: .isDirectory),
        deepEvery: 1
      )
      let imported = try await Migrator.importStores(options)
      #expect(imported.counts["stores"] == 2)
      #expect(imported.issues.contains { $0.severity == .skipped && $0.location == "users/\(V1Fixture.owner)" })
      let verified = try await Migrator.verify(options)
      #expect(!verified.hasMismatch)
      let database = try Database(directory: options.dataDirectory)
      let rows = await TargetRows(database: database)
      let kept = try await rows.find(PreferencesRecord.Key(owner: V1Fixture.owner))
      try await database.close()
      #expect(kept?.profile == "Answer briefly.")
    }
  }

  @Test func targetsInsideTheSourceAreRefused() async throws {
    try await withTemporaryDirectory { directory in
      let fixture = try V1Fixture(at: directory.appending(path: ".harmony"))
      let options = MigrationOptions(
        source: fixture.root, owner: V1Fixture.owner, dataDirectory: fixture.root.appending(path: "v2"), filesDirectory: directory.appending(path: "files"))
      await #expect(throws: MigrationError.targetInsideSource(fixture.root.appending(path: "v2"))) {
        try await Migrator.importStores(options)
      }
    }
  }

  @Test func aDirectoryWithoutAStoreIsRefused() async throws {
    try await withTemporaryDirectory { directory in
      let options = MigrationOptions(
        source: directory, owner: "u", dataDirectory: directory.appending(path: "a/data"), filesDirectory: directory.appending(path: "a/files"))
      await #expect(throws: MigrationError.noStore(directory)) { try await Migrator.importStores(options) }
    }
  }
}
