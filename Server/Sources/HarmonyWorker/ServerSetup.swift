import Foundation
import HarmonyCore
import KwiftDB

/// What every server instance does once at start, through the leader
/// (docs/DATA.md, Server setup).
///
/// A replicated database is written only through its log, so even the table
/// catalog and the model catalog go through server-only mutations. Each
/// instance runs both; they are idempotent, so the second run changes nothing.
public enum ServerSetup {
  /// Creates Harmony's tables and publishes `providers`, then returns.
  ///
  /// Waits for a leader: on a fresh group the first calls fail with a
  /// `ReplicationError` until one is elected.
  ///
  /// - Throws: When a table exists with another schema, or the server stops.
  public static func prepare(_ server: SyncServer, providers: [ProviderRecord], retryEvery delay: Duration = .milliseconds(200)) async throws {
    try await untilLeaderAnswers(every: delay) { try await server.call(.schemaInstall, Empty()) }
    try await untilLeaderAnswers(every: delay) { try await server.call(.catalogPublish, CatalogPublication(providers: providers)) }
  }

  /// Marks `HARMONY_OWNER`'s account as the server's owner (docs/DATA.md,
  /// Accounts); does nothing when it is not set.
  ///
  /// - Throws: When the mutation fails.
  public static func markOwner(_ server: SyncServer, environment: [String: String]) async throws {
    guard let owner = environment["HARMONY_OWNER"], !owner.isEmpty else { return }
    let at = Int64(Date().timeIntervalSince1970 * 1000)
    try await server.call(.accountOwner, AccountOwnerMark(owner: owner, at: at))
  }

  private static func untilLeaderAnswers(every delay: Duration, _ operation: () async throws -> Void) async throws {
    while true {
      do {
        return try await operation()
      } catch is ReplicationError {
        // No leader yet, or it changed while the call was in flight.
        try await Task.sleep(for: delay)
      }
    }
  }
}

/// The setup mutations.
enum SetupMutations {
  /// Installs the schema inside the leader's run, so the catalog change is
  /// one log entry like any other write.
  static let installSchema = MutationFunction(name: ServerMutationName.schemaInstall.rawValue, access: .server) { run, _, _ in
    try await HarmonySchema.install(into: run.tables())
    return .null
  }

  /// Makes `providers` hold exactly the published rows.
  static func publishCatalog(_ rows: HarmonyRows, _ publication: CatalogPublication) async throws {
    let existing = try await rows.all(ProviderRecord.self)
    for old in existing where !publication.providers.contains(where: { $0.provider == old.provider }) {
      try await rows.remove(old.key)
    }
    for provider in publication.providers where !existing.contains(provider) {
      try await rows.save(provider)
    }
  }
}

/// The arguments of `harmony-catalog-publish`.
struct CatalogPublication: Codable, Sendable {
  var providers: [ProviderRecord]
}

/// No arguments.
struct Empty: Codable, Sendable {}
