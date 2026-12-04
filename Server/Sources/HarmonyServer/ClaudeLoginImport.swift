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
/// It runs once at start, when `HARMONY_OWNER` is set, ACS secret
/// `harmony-import-claude-refresh` holds refresh tokens and the owner has no
/// Claude login yet: it trades a refresh token for a fresh grant (Claude
/// rotates the refresh token on every use) and saves the login like a sign-in
/// would. The tokens are tried newest first; Claude refusing one (400, 401 or
/// 403, as an OAuth token endpoint refuses a spent grant) moves to the next,
/// logged by fingerprint.
struct ClaudeLoginImport: Sendable {
  /// The account the login belongs to.
  let owner: String
  /// The refresh tokens of the login, newest first.
  let refreshes: SecretKeys

  /// The import for the owner in `environment`; nil when either is not set.
  init?(environment: [String: String], refreshes: SecretKeys) {
    guard let owner = environment["HARMONY_OWNER"], !owner.isEmpty, !refreshes.isEmpty else { return nil }
    self.owner = owner
    self.refreshes = refreshes
  }

  /// Saves the login unless the owner already has a Claude login.
  func run(rows: ModelLoginRows, transport: any HTTPTransport, logger: Logger) async {
    do {
      guard try await rows.logins(of: owner, with: .claude).isEmpty else { return }
      let grant = try await grant(transport: transport, logger: logger)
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

  /// A grant for the first refresh token Claude accepts.
  private func grant(transport: any HTTPTransport, logger: Logger) async throws -> OAuthTokenGrant {
    for (index, refresh) in refreshes.keys.enumerated() {
      do {
        return try await ClaudeSignIn.refresh(refresh, transport: transport)
      } catch AIError.service(let failure) where [400, 401, 403].contains(failure.status) && index + 1 < refreshes.keys.count {
        logger.warning(
          """
          \(ServerSecret.claudeImport.variable) token \(SecretKeys.fingerprint(of: refresh)) was refused \
          (HTTP \(failure.status)); trying token \(SecretKeys.fingerprint(of: refreshes.keys[index + 1]))
          """)
      }
    }
    throw ServerSecretsError.noKeys(name: ServerSecret.claudeImport.name)
  }
}
