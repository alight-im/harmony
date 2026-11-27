import Foundation
import HarmonyCore
import KwiftDB
import Logging

extension HarmonyServerMain {
  /// Opens the database of record, with every pending migration applied
  /// first (docs/DATA.md, Database migrations).
  ///
  /// A lone server migrates before anything else touches the database: no
  /// sync, no worker, no HTTP. A failed migration restores the checkpoint the
  /// run took and the server refuses to start, logging why.
  ///
  /// A member of a replication group writes its database only through the
  /// log, and migrations write the raw database, so a member does not
  /// migrate; it logs what is pending and starts.
  static func openDatabase(_ configuration: ServerConfiguration) async throws -> Database {
    let logger = Logger(label: "harmony.migrations")
    let migrator = try HarmonyMigrations.migrator(dataDirectory: configuration.dataDirectory)
    guard configuration.replication == nil else {
      logger.warning(
        "replication group member: database migrations are not applied",
        metadata: ["migrations": "\(HarmonyMigrations.all.map { "\($0.id) \($0.name)" })"])
      return try Database(directory: configuration.dataDirectory)
    }
    do {
      return try await migrator.open { line in logger.notice("\(line)") }
    } catch {
      logger.critical("database migration failed; the server will not start", metadata: ["error": "\(error)"])
      throw error
    }
  }
}
