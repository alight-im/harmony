import HarmonyCore
import KwiftDB

/// The server's `account_identities` rows (docs/DATA.md, Sign-in), for the
/// sign-in code outside the worker.
public struct AccountIdentityLinks: Sendable {
  let server: SyncServer
  let database: Database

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

extension AccountIdentityLinks {
  /// Records the Alight programs `owner`'s token carried, on the leader.
  public func save(programs: [String], of owner: String, at: Int64) async throws {
    _ = try await server.call(.accountPrograms, AccountProgramsRecord(owner: owner, programs: programs, verified: at), answer: AccountProgramsRecord.self)
  }

  /// The programs `owner`'s last token carried; none when never recorded.
  public func programs(of owner: String) async throws -> AccountProgramsRecord? {
    try await WorkerReads.read(database) { rows in try await rows.find(AccountProgramsRecord.Key(owner: owner)) }
  }
}
