import HarmonyCore

/// The server's mutations for accounts (docs/DATA.md, Accounts).
enum AccountWorkerMutations {
  /// Marks `mark.owner` as the server's owner, making its row on `max20x`
  /// when it has none, and unmarks every other account. Answers how many
  /// rows it changed.
  static func markOwner(_ rows: HarmonyRows, _ mark: AccountOwnerMark) async throws -> Int {
    var changed = 0
    for var record in try await rows.all(AccountRecord.self, where: [])
    where record.owner != mark.owner && record.serverOwner != nil {
      record.serverOwner = nil
      try await rows.save(record)
      changed += 1
    }
    if var record = try await rows.find(AccountRecord.Key(owner: mark.owner)) {
      guard record.serverOwner != true else { return changed }
      record.serverOwner = true
      try await rows.save(record)
    } else {
      try await rows.save(AccountRecord(owner: mark.owner, tier: "max20x", created: mark.at, serverOwner: true))
    }
    return changed + 1
  }

  /// Writes `link` unless its identity already has a row, and answers the
  /// row that holds: the first link of an identity wins, so two sign-ins
  /// racing to link one person can never give them two accounts.
  static func linkIdentity(_ rows: HarmonyRows, _ link: AccountIdentityRecord) async throws -> AccountIdentityRecord {
    if let existing = try await rows.find(link.key) { return existing }
    try await rows.save(link)
    return link
  }

  /// Replaces the account's recorded Alight programs (docs/DATA.md, Sign-in).
  static func savePrograms(_ rows: HarmonyRows, _ record: AccountProgramsRecord) async throws -> AccountProgramsRecord {
    if let existing = try await rows.find(record.key), existing.verified > record.verified { return existing }
    try await rows.save(record)
    return record
  }
}
