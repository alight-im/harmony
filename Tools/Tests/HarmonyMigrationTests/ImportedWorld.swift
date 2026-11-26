import Foundation
import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyMigration

/// A V1 fixture, imported into a fresh V2 database and file store.
struct ImportedWorld {
  let directory: URL
  let fixture: V1Fixture
  let options: MigrationOptions
  let summary: MigrationSummary

  var files: LocalFileStore { get throws { try LocalFileStore(root: options.filesDirectory) } }

  /// Builds the fixture, imports it, and runs `body`.
  static func with<T>(_ body: (ImportedWorld) async throws -> T) async throws -> T {
    try await withTemporaryDirectory { directory in
      let fixture = try V1Fixture(at: directory.appending(path: ".harmony", directoryHint: .isDirectory))
      let options = MigrationOptions(
        source: fixture.root,
        owner: V1Fixture.owner,
        dataDirectory: directory.appending(path: "v2/data", directoryHint: .isDirectory),
        filesDirectory: directory.appending(path: "v2/files", directoryHint: .isDirectory),
        deepEvery: 1
      )
      let summary = try await Migrator.importStores(options)
      return try await body(ImportedWorld(directory: directory, fixture: fixture, options: options, summary: summary))
    }
  }

  /// Runs `body` with read access to the imported database.
  func rows<T>(_ body: (TargetRows) async throws -> T) async throws -> T {
    let database = try Database(directory: options.dataDirectory)
    let rows = await TargetRows(database: database)
    let value: T
    do {
      value = try await body(rows)
    } catch {
      do {
        try await database.close()
      } catch let closeError {
        Issue.record("could not close the database after a failure: \(closeError)")
      }
      throw error
    }
    try await database.close()
    return value
  }

  func conversation(_ id: String, owner: String = V1Fixture.owner) async throws -> ConversationRecord {
    let found = try await rows { try await $0.find(ConversationRecord.Key(owner: owner, conversation: id)) }
    return try #require(found)
  }

  func message(_ id: String, in conversation: String, owner: String = V1Fixture.owner) async throws -> MessageRecord {
    let found = try await rows { try await $0.find(MessageRecord.Key(owner: owner, conversation: conversation, message: id)) }
    return try #require(found)
  }
}

