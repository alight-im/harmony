import Foundation
import HarmonyAuth
import HarmonyCore
import KwiftDB
import Logging

/// Turns a session's `hello` credentials into its identity.
///
/// The credentials are a token as text: an Alight Account access token or,
/// until Clerk sign-in ends, a Clerk session token from the app; a fixed
/// account token; or a tunnel agent's `tunnel:<owner>:<device>:<key>`
/// (docs/DATA.md, Sign-in and Tunnel). The identity is the account as text,
/// which every Harmony function uses as the owner of what it reads and writes.
struct SignIn: Sendable {
  let alight: AlightAccountSignIn?
  let clerk: ClerkSessionVerifier?
  /// When Clerk session tokens stop being accepted; nil while they are.
  let clerkEnds: Date?
  let tokens: AccountTokens?
  /// Where tunnel devices are looked up.
  let database: Database
  let logger: Logger
  var now: @Sendable () -> Date = Date.init

  /// The identity for `credentials`.
  ///
  /// - Throws: `FunctionFailure.refused("sign in required…")` when neither a
  ///   fixed token, a known tunnel device's key, a valid Alight Account
  ///   access token nor an accepted Clerk session token was given.
  func authenticate(_ credentials: Value) async throws -> Value {
    guard case .text(let token) = credentials else { throw Self.required }
    if token.hasPrefix("tunnel:") {
      return try await tunnel(token)
    }
    if let account = tokens?.account(for: token) {
      logger.info("signed in", metadata: ["account": "\(account)", "by": "token"])
      return .text(account)
    }
    let issuer: String?
    do { issuer = try UnverifiedTokenIssuer.issuer(of: token) } catch {
      logger.notice("sign in refused", metadata: ["error": "\(error)"])
      throw FunctionFailure.refused("sign in required: \(error)")
    }
    if let alight, issuer == alight.verifier.pool.issuer.absoluteString {
      let account: String
      do { account = try await alight.owner(for: token) } catch {
        logger.notice("sign in refused", metadata: ["error": "\(error)", "by": "alight"])
        throw FunctionFailure.refused("sign in required: \(error)")
      }
      logger.info("signed in", metadata: ["account": "\(account)", "by": "alight"])
      return .text(account)
    }
    return try await clerkAccount(token)
  }

  /// The Clerk user `token` signs in as, while Clerk sign-in lasts.
  private func clerkAccount(_ token: String) async throws -> Value {
    guard let clerk else {
      logger.notice("sign in refused", metadata: ["error": "no Clerk verifier is configured"])
      throw Self.required
    }
    if let clerkEnds, now() >= clerkEnds {
      logger.notice("sign in refused", metadata: ["error": "Clerk sign-in ended", "by": "clerk"])
      throw FunctionFailure.refused("sign in required: update Harmony and sign in with your Alight Account")
    }
    let account: String
    do { account = try await clerk.account(for: token) } catch {
      logger.notice("sign in refused", metadata: ["error": "\(error)", "by": "clerk"])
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
