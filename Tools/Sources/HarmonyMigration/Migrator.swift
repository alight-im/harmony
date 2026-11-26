import Foundation
import HarmonyCore
import KwiftDB

/// Brings V1 stores into a V2 database and file store, and checks the result (docs/DATA.md, Migration from V1).
public enum Migrator {
  /// Writes every V1 store under `options.source` into the V2 database and file store, then closes the database.
  ///
  /// Re-running is safe: every row is keyed by its V1 id and replaces the row a former run wrote, and a blob already
  /// stored with the same size is left alone. The source is only read.
  ///
  /// - Parameter report: Collects counts and issues, also when the run throws.
  /// - Returns: The summary of `report`.
  @discardableResult
  public static func importStores(_ options: MigrationOptions, report: MigrationReport = MigrationReport()) async throws -> MigrationSummary {
    let entries = try SourceStores.find(in: options.source, owner: options.owner)
    try checkTargets(options)
    try FileManager.default.createDirectory(at: options.dataDirectory, withIntermediateDirectories: true)
    let database = try Database(directory: options.dataDirectory)
    let rows = await TargetRows(database: database)
    do {
      try await rows.install()
      let sink = ImportSink(rows: rows, files: try LocalFileStore(root: options.filesDirectory), report: report)
      try await migrate(entries, into: sink, report: report)
    } catch {
      throw await close(database, after: error)
    }
    try await database.close()
    return await report.summary()
  }

  /// Closes `database` on a path that is already failing with `failure`, and answers the error to throw:
  /// `failure` itself, or an error carrying both when the close fails too.
  private static func close(_ database: Database, after failure: any Error) async -> any Error {
    do {
      try await database.close()
      return failure
    } catch {
      return MigrationError.cleanupFailed("closing the database: \(error)", after: "\(failure)")
    }
  }

  /// Walks the same stores and compares every row and blob with the V2 side, and the V2 table sizes with the source counts.
  ///
  /// Writes nothing to the source, the database or the file store.
  ///
  /// - Returns: The summary; `hasMismatch` is true when something is missing or differs.
  @discardableResult
  public static func verify(_ options: MigrationOptions, report: MigrationReport = MigrationReport()) async throws -> MigrationSummary {
    let entries = try SourceStores.find(in: options.source, owner: options.owner)
    try checkTargets(options)
    let database = try Database(directory: options.dataDirectory)
    let rows = await TargetRows(database: database)
    do {
      let sink = VerifySink(rows: rows, files: try LocalFileStore(root: options.filesDirectory), report: report, deepEvery: options.deepEvery)
      try await migrate(entries, into: sink, report: report)
      try await VerifyCounts.compare(rows: rows, report: report)
    } catch {
      throw await close(database, after: error)
    }
    try await database.close()
    return await report.summary()
  }

  private static func migrate<Sink: MigrationSink>(_ entries: [SourceStores.Entry], into sink: Sink, report: MigrationReport) async throws {
    for entry in entries {
      guard !entry.isLeftover else {
        await report.issue(
          .skipped, entry.store.label,
          "the owner's store is store/; this one is a leftover and stays in the backup only")
        continue
      }
      await report.count("stores")
      try await StoreMigration(store: entry.store, owner: entry.owner, isRoot: entry.isRoot, sink: sink, report: report).run()
    }
  }

  private static func checkTargets(_ options: MigrationOptions) throws {
    let source = options.source.standardizedFileURL.path
    for target in [options.dataDirectory, options.filesDirectory] {
      let path = target.standardizedFileURL.path
      if path == source || path.hasPrefix(source + "/") { throw MigrationError.targetInsideSource(target) }
    }
  }
}
