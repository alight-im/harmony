import AI
import AISubscriptions
import AISubscriptionsInternal
import Foundation
import HarmonyAuth
import HarmonyCore
import HarmonyWorker
import Logging

/// Runs the server's half of model sign-ins (docs/DATA.md, Model logins):
/// writes the authorize address of each new request, and trades the code of
/// each request the browser came back to for a saved login. The code is
/// traded through the tunnel of the computer the login is for.
struct ModelSignInWorker: Sendable {
  /// How often waiting requests are read.
  static let interval: Duration = .milliseconds(250)

  private static let logger = Logger(label: "harmony.model-sign-in")

  let rows: ModelLoginRows
  let relay: ModelRelay
  /// This host's `urn:uuid:` id for OpenAI.
  let hostID: String
  let openAITokens: IDTokenVerifier
  var now: @Sendable () -> Date = Date.init

  /// Handles waiting requests every ``interval`` until cancelled.
  func run() async {
    while !Task.isCancelled {
      do {
        for request in try await rows.waitingRequests() { await handle(request) }
      } catch {
        Self.logger.error("sign-in requests not read", metadata: ["error": "\(error)"])
      }
      do { try await Task.sleep(for: Self.interval) } catch { return }
    }
  }

  private func handle(_ request: ModelLoginRequestRecord) async {
    do {
      switch request.state {
      case .starting: try await open(request)
      case .open: try await exchange(request)
      case .exchanging, .linked, .failed: break
      }
    } catch {
      Self.logger.notice(
        "sign-in failed", metadata: ["request": "\(request.request)", "error": "\(error)"])
      do { try await rows.update(request.settled(.failed, error: Self.reason(error))) } catch {
        Self.logger.error("sign-in failure not saved", metadata: ["error": "\(error)"])
      }
    }
  }

  /// Makes the PKCE values and the authorize address.
  private func open(_ request: ModelLoginRequestRecord) async throws {
    let pkce = PKCE()
    var next = request
    next.verifier = pkce.verifier
    next.oauthState = pkce.state
    next.nonce = pkce.nonce
    switch request.provider {
    case .claude:
      next.url =
        ClaudeSignIn.authorize(
          redirect: request.redirect, challenge: pkce.challenge, state: pkce.state
        )
        .absoluteString
    case .openai:
      // The client id OpenAI issued an earlier sign-in of this account is
      // reused; the first sign-in registers.
      let client = try await rows.logins(of: request.owner, with: .openai).compactMap(\.client)
        .first
      next.client = client
      next.url =
        OpenAISignIn.authorize(
          client: client, redirect: request.redirect, challenge: pkce.challenge, state: pkce.state,
          nonce: pkce.nonce, hostID: hostID, agentName: "Harmony"
        ).absoluteString
    case .nvidiaNIM, .openRouter, .devin:
      throw SignInFailure("\(request.provider.title) uses an API key instead of browser sign-in.")
    }
    next.state = .open
    try await rows.update(next)
  }

  /// Checks the callback and trades its code for a saved login.
  private func exchange(_ request: ModelLoginRequestRecord) async throws {
    guard let code = request.code, let verifier = request.verifier, let state = request.oauthState,
      request.returnedState == state
    else { throw SignInFailure("The sign-in came back without its state. Try again.") }
    var exchanging = request
    exchanging.state = .exchanging
    try await rows.update(exchanging)

    let transport = relay.transport(owner: request.owner, device: request.device)
    let grant: OAuthTokenGrant
    let email: String
    switch request.provider {
    case .claude:
      grant = try await ClaudeSignIn.exchange(
        code: code, state: state, verifier: verifier, redirect: request.redirect,
        transport: transport)
      guard let address = grant.email, !address.isEmpty else {
        throw SignInFailure("Claude did not name the account.")
      }
      email = address
    case .openai:
      guard let client = request.client, client != OpenAISignIn.registrationClient else {
        throw SignInFailure("OpenAI did not issue a client id. Try again.")
      }
      grant = try await OpenAISignIn.exchange(
        code: code, client: client, verifier: verifier, redirect: request.redirect,
        transport: transport)
      guard let idToken = grant.idToken, let nonce = request.nonce else {
        throw SignInFailure("OpenAI sent no ID token.")
      }
      email = try await openAITokens.email(in: idToken, audience: client, nonce: nonce)
      let scopes = Set((grant.scope ?? "").split(separator: " ").map(String.init))
      guard scopes.contains(OpenAISignIn.directUse) else {
        throw SignInFailure("This OpenAI plan cannot be used directly by apps.")
      }
    case .nvidiaNIM, .openRouter, .devin:
      throw SignInFailure("\(request.provider.title) uses an API key instead of browser sign-in.")
    }

    let at = Int64(now().timeIntervalSince1970 * 1000)
    let logins = try await rows.logins(of: request.owner, with: request.provider)
    // Signing the same account in again on the same computer replaces its
    // tokens and keeps its place in the rotation; on another computer it is
    // that computer's own login, with its own tokens (one holder per login).
    let existing = logins.first { $0.email.lowercased() == email.lowercased() && $0.holder == request.device }
    let login = ModelLoginRecord(
      owner: request.owner,
      login: existing?.login ?? UUID().uuidString.lowercased(),
      provider: request.provider,
      email: email,
      order: existing?.order ?? ((logins.map(\.order).max() ?? -1) + 1),
      access: grant.access,
      refresh: grant.refresh,
      expires: Int64(grant.expires.timeIntervalSince1970 * 1000),
      client: request.provider == .openai ? request.client : nil,
      idToken: grant.idToken,
      windows: existing?.windows,
      quotaUpdated: existing?.quotaUpdated,
      created: existing?.created ?? at,
      updated: at,
      holder: request.device)
    try await rows.save(login)
    try await rows.update(exchanging.settled(.linked, login: login.login))
  }

  /// What the person is told when a sign-in fails.
  private static func reason(_ error: any Error) -> String {
    switch error {
    case let failure as SignInFailure: failure.message
    case AIError.service(let failure): failure.message
    case let token as IDTokenError: "OpenAI's ID token was not accepted (\(token))."
    default: "The sign-in failed: \(error)."
    }
  }
}
