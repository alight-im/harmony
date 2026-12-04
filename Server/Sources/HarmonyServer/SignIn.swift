import Foundation
import AlightDelegation
import HarmonyAuth
import HarmonyCore
import HarmonyWorker
import KwiftDB
import Logging

/// Turns a session's `hello` credentials into its identity.
///
/// The credentials are a token as text: an Alight Account access token; an
/// Alight delegation token for a hook session; a fixed account token; or a
/// tunnel agent's `tunnel:<owner>:<device>:<key>`
/// (docs/DATA.md, Sign-in and Tunnel). The identity is the account as text,
/// which every Harmony function uses as the owner of what it reads and writes.
struct SignIn: Sendable {
  let alight: AlightAccountSignIn?
  /// Verifies the delegation tokens hook sessions sign in with
  /// (docs/HOOKS.md); nil turns hooks off.
  var hooks: HookTokenVerifier? = nil
  let tokens: AccountTokens?
  /// Where tunnel devices are looked up.
  let database: Database
  let logger: Logger

  /// The identity for `credentials`.
  ///
  /// - Throws: `FunctionFailure.refused("sign in required…")` when neither a
  ///   fixed token, a known tunnel device's key nor a valid Alight Account
  ///   access token was given.
  func authenticate(_ credentials: Value) async throws -> Value {
    guard case .text(let token) = credentials else { throw Self.required }
    if token.hasPrefix("tunnel:") {
      return try await tunnel(token)
    }
    if token.hasPrefix(DelegationToken.prefix) {
      return try await hook(token)
    }
    if let account = tokens?.account(for: token) {
      logger.info("signed in", metadata: ["account": "\(account)", "by": "token"])
      return .text(account)
    }
    // Every other token is an Alight Account access token; the verifier
    // refuses anything else.
    guard let alight else {
      logger.notice("sign in refused", metadata: ["error": "Alight Account sign-in is not configured"])
      throw token.hasPrefix("alt1.") ? Self.unavailable : Self.required
    }
    let account: String
    do { account = try await alight.signIn(token).owner } catch {
      logger.notice("sign in refused", metadata: ["error": "\(error)", "by": "alight"])
      switch error {
      case .starting, .programsNotRecorded, .linkUnreadable, .linkNotWritten, .token(.keysUnavailable):
        throw Self.unavailable
      case .unlinked, .token: throw Self.required
      }
    }
    logger.info("signed in", metadata: ["account": "\(account)", "by": "alight"])
    return .text(account)
  }

  /// A hook session's grant (docs/HOOKS.md, Transport): a document, so no
  /// function that needs an account (`Caller.owner`) accepts it. The
  /// token's subject must already have a Harmony account.
  private func hook(_ token: String) async throws -> Value {
    guard let hooks, let alight else {
      logger.notice("hook sign in refused", metadata: ["error": "hooks are not configured"])
      throw FunctionFailure.refused("hooks are off on this server")
    }
    let verified: (claims: DelegationClaims, callbackOrigins: [String])
    do { verified = try await hooks.verify(token) } catch {
      logger.notice("hook sign in refused", metadata: ["error": "\(error)"])
      throw FunctionFailure.refused("sign in required: \(error)")
    }
    let claims = verified.claims
    let owner: String?
    do { owner = try await alight.existingOwner(ofSubject: claims.subject) } catch {
      throw FunctionFailure.refused("sign in required: \(error)")
    }
    guard let owner else {
      logger.notice("hook sign in refused: no Harmony account", metadata: ["subject": "\(claims.subject)", "actor": "\(claims.actor)"])
      throw FunctionFailure.refused("no-harmony-account: the person who asked has never signed in to Harmony")
    }
    let grant = HookGrant(
      owner: owner, actor: claims.actor, subject: claims.subject, organization: claims.organization, seat: claims.seat,
      scopes: claims.scopes, resource: claims.resource, callbackOrigins: verified.callbackOrigins, token: claims.id)
    logger.info("hook signed in", metadata: [
      "account": "\(owner)", "actor": "\(claims.actor)", "token": "\(claims.id)", "resource": "\(claims.resource)",
    ])
    return try ValueEncoder().encode(grant)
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

  static let unavailable = FunctionFailure.refused("Sign-in is temporarily unavailable. Try again shortly.")
  private static let required = FunctionFailure.refused("sign in required")
}
