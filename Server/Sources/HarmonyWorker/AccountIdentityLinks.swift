import HarmonyCore
import KwiftDB

/// The server's `account_identities` rows (docs/DATA.md, Sign-in), for the
/// sign-in code outside the worker.
public struct AccountIdentityLinks: Sendable {
  private let server: SyncServer
  private let database: Database

  public init(server: SyncServer, database: Database) {
    self.server = server
    self.database = database
  }

  /// The row of the identity `key` names, read from this instance's copy.
  public func find(_ key: AccountIdentityRecord.Key) async throws -> AccountIdentityRecord? {
    try await WorkerReads.read(database) { rows in try await rows.find(key) }
  }

  /// Writes `link` on the leader unless the identity already has a row, and
  /// answers the row that holds.
  public func link(_ link: AccountIdentityRecord) async throws -> AccountIdentityRecord {
    try await server.call(.accountIdentityLink, link, answer: AccountIdentityRecord.self)
  }
}
