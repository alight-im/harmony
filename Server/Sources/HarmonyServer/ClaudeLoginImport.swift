import AI
import AISubscriptions
import AISubscriptionsInternal
import Foundation
import HarmonyCore
import HarmonyWorker
import Logging

/// Moves a Claude subscription login the server held before per-account
/// logins into its owner's account (docs/DATA.md, Model logins: imported
/// logins), so the owner keeps Claude without signing in again.
///
/// It runs once at start, when `HARMONY_OWNER` and
/// `HARMONY_IMPORT_CLAUDE_REFRESH` are set and the owner has no Claude login
/// yet: it trades the refresh token for a fresh grant (Claude rotates the
/// refresh token on every use) and saves the login like a sign-in would.
struct ClaudeLoginImport: Sendable {
  /// The account the login belongs to.
  let owner: String
  /// The newest refresh token of the login.
  let refresh: String

  /// Reads the import from the environment; nil when it is not set.
  init?(environment: [String: String]) {
    guard let owner = environment["HARMONY_OWNER"], !owner.isEmpty,
          let refresh = environment["HARMONY_IMPORT_CLAUDE_REFRESH"], !refresh.isEmpty
    else { return nil }
    self.owner = owner
    self.refresh = refresh
  }

  /// Saves the login unless the owner already has a Claude login.
  func run(rows: ModelLoginRows, transport: any HTTPTransport, logger: Logger) async {
    do {
      guard try await rows.logins(of: owner, with: .claude).isEmpty else { return }
      let grant = try await ClaudeSignIn.refresh(refresh, transport: transport)
      let now = Int64(Date().timeIntervalSince1970 * 1000)
      try await rows.save(ModelLoginRecord(
        owner: owner, login: UUID().uuidString.lowercased(), provider: .claude,
        email: grant.email ?? "Claude subscription", order: 0,
        access: grant.access, refresh: grant.refresh, expires: Int64(grant.expires.timeIntervalSince1970 * 1000),
        created: now, updated: now))
      logger.info("imported the server's Claude login into its owner's account")
    } catch {
      logger.error("Claude login not imported", metadata: ["error": "\(error)"])
    }
  }
}
