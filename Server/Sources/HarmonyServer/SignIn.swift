import HarmonyAuth
import HarmonyCore
import KwiftDB
import Logging

/// Turns a session's `hello` credentials into its identity.
///
/// The credentials are a token as text: a Clerk session token from the app,
/// a fixed account token, or a tunnel agent's `tunnel:<owner>:<device>:<key>`
/// (docs/DATA.md, Tunnel). The identity is the account as text, which every
/// Harmony function uses as the owner of what it reads and writes.
struct SignIn: Sendable {
  let clerk: ClerkSessionVerifier?
  let tokens: AccountTokens?
  /// Where tunnel devices are looked up.
  let database: Database
  let logger: Logger

  /// The identity for `credentials`.
  ///
  /// - Throws: `FunctionFailure.refused("sign in required")` when neither a
  ///   fixed token, a known tunnel device's key nor a valid Clerk session
  ///   token was given.
  func authenticate(_ credentials: Value) async throws -> Value {
    guard case .text(let token) = credentials else { throw Self.required }
    if token.hasPrefix("tunnel:") {
      return try await tunnel(token)
    }
    if let account = tokens?.account(for: token) {
      logger.info("signed in", metadata: ["account": "\(account)", "by": "token"])
      return .text(account)
    }
    guard let clerk else {
      logger.notice("sign in refused", metadata: ["error": "no Clerk verifier is configured"])
      throw Self.required
    }
    let account: String
    do { account = try await clerk.account(for: token) } catch {
      logger.notice("sign in refused", metadata: ["error": "\(error)"])
      throw FunctionFailure.refused("sign in required: \(error)")
    }
    logger.info("signed in", metadata: ["account": "\(account)", "by": "clerk"])
    return .text(account)
  }

  /// The owner of the tunnel device `token` names, when its key matches.
  private func tunnel(_ token: String) async throws -> Value {
    let parts = token.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 4 else { throw Self.required }
    let key = TunnelDeviceRecord.Key(owner: parts[1], device: parts[2])
    let result = try await database.runRecorded(commitWrites: false, readOnly: true) { run in
      try await HarmonyRows(run).find(key)
    }
    guard case .success(let found) = result.outcome, let device = found,
          TunnelKeyHash.matches(key: parts[3], stored: device.keyHash) else {
      logger.notice("tunnel sign in refused", metadata: ["device": "\(parts[2])"])
      throw Self.required
    }
    logger.info("signed in", metadata: ["account": "\(device.owner)", "by": "tunnel", "device": "\(device.device)"])
    return .text(device.owner)
  }

  private static let required = FunctionFailure.refused("sign in required")
}
