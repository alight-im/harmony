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
  public static func migrator(dataDirectory: URL) throws -> DatabaseMigrator {
    try DatabaseMigrator(
      directory: dataDirectory,
      checkpoints: dataDirectory.appending(path: checkpointsName, directoryHint: .isDirectory),
      migrations: all)
  }
}
