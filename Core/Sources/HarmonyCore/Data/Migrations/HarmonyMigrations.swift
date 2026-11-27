import Foundation
import KwiftDB

/// Every migration of Harmony's database, in id order (docs/DATA.md,
/// Database migrations).
///
/// To add one: write a ``DatabaseMigration`` in this folder, give it the next
/// id, and append it to ``all``. Never renumber, reorder or remove an entry;
/// a migration that turns out wrong is corrected by a new one.
public enum HarmonyMigrations {
  /// The migrations, by ascending id.
  public static let all: [any DatabaseMigration] = [
    KeyspaceNumberEncodingMigration(),
    PreferencesModelNamesMigration(),
    PagesTypedBlocksMigration(),
  ]

  /// The directory inside a data directory that holds migration checkpoints.
  public static let checkpointsName = "migration-checkpoints"

  /// The migrator for the database in `dataDirectory`, keeping its
  /// checkpoints in `migration-checkpoints` inside it, on the same file
  /// system, so checkpoints link tables instead of copying them.
  ///
  /// - Throws: ``LegacyNumberKeysRefusal`` while the process is set to use
  ///   the legacy numeric key encoding: migration 1 moves every key to the
  ///   specification encoding, so a build that has it reads and writes only
  ///   that encoding. A server left on the legacy switch after migrating
  ///   reads every table as empty and writes rows where nothing finds them
  ///   (2026-11-27).
  public static func migrator(dataDirectory: URL) throws -> DatabaseMigrator {
    if ProcessInfo.processInfo.environment[LegacyNumberKeysRefusal.variable] == "1" { throw LegacyNumberKeysRefusal() }
    return try DatabaseMigrator(
      directory: dataDirectory,
      checkpoints: dataDirectory.appending(path: checkpointsName, directoryHint: .isDirectory),
      migrations: all)
  }

  /// Surveys what migration 1 would do to the database in `directory`,
  /// which no one may have open, without writing to it: meant for a
  /// checkpoint copy (``DatabaseMigrator/checkpoint(into:)``) taken while
  /// the server was briefly stopped, so the server can serve again while the
  /// survey runs.
  ///
  /// - Returns: The survey, or nil when the database's ledger already
  ///   records migration 1.
  public static func surveyKeyspaceEncoding(
    directory: URL, log: @Sendable (String) -> Void
  ) async throws -> KeyspaceEncodingSurvey? {
    let status = try await migrator(dataDirectory: directory).status()
    guard !status.applied.contains(where: { $0.id == KeyspaceNumberEncodingMigration().id }) else { return nil }
    let database = try Database(directory: directory)
    do {
      let survey = try await KeyspaceNumberEncodingMigration.survey(database, log: log)
      try await database.close()
      return survey
    } catch {
      do { try await database.close() } catch let closeError {
        log("closing \(directory.path) after the failed survey failed too: \(closeError)")
      }
      throw error
    }
  }
}

/// Refuses to run Harmony's database while the legacy numeric key encoding
/// is switched on (``HarmonyMigrations/migrator(dataDirectory:)``).
public struct LegacyNumberKeysRefusal: Error, CustomStringConvertible {
  /// The environment variable that switches KwiftDB to the legacy encoding.
  public static let variable = "KWIFTDB_TEMPORARY_LEGACY_NUMBER_KEYS"

  public var description: String {
    "\(Self.variable)=1 is set, but this build migrates the database to the specification key encoding "
      + "and reads only that: remove the variable from the server's environment"
  }
}
