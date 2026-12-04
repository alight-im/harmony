import AI
import AISubscriptions
import AISubscriptionsInternal
import Foundation
import HarmonyCore
import HarmonyWorker

/// Keeps one linked login usable: hands out its credential and refreshes an
/// expiring OAuth token or one rejected by the provider, saving rotated
/// tokens to `model_logins` before using them. NVIDIA API keys stay static.
///
/// One refresh runs at a time: providers rotate the refresh token, so two
/// concurrent refreshes would leave one holding a dead token. Callers that
/// arrive during a refresh wait for its result.
actor ModelLoginSession {
  /// How long before expiry a token is replaced, in milliseconds.
  static let refreshMargin: Int64 = 5 * 60 * 1000

  private(set) var record: ModelLoginRecord
  private let rows: ModelLoginRows
  private let now: @Sendable () -> Date
  /// Callers waiting on the refresh in flight; nil when none runs.
  private var waiting: [CheckedContinuation<ModelLoginRecord, any Error>]?

  init(
    record: ModelLoginRecord, rows: ModelLoginRows, now: @escaping @Sendable () -> Date
  ) {
    self.record = record
    self.rows = rows
    self.now = now
  }

  /// Takes a newer copy of the row, such as a sign-in that replaced the tokens.
  func adopt(_ newer: ModelLoginRecord) {
    if newer.updated > record.updated { record = newer }
  }

  /// A token good for at least ``refreshMargin``, refreshing first when
  /// needed, through `transport`: the tunnel of the computer the request
  /// leaves from.
  func accessToken(through transport: any HTTPTransport) async throws -> String {
    // A Devin login keeping only a `cog_` key mints its first session token.
    if record.provider == .devin, record.access.isEmpty, DevinSessionMint.isAPIKey(record.refresh) {
      return try await refresh(replacing: record.access, through: transport).access
    }
    if record.provider.usesAPIKey { return record.access }
    if !record.access.isEmpty, record.expires - milliseconds() > Self.refreshMargin {
      return record.access
    }
    return try await refresh(replacing: record.access, through: transport).access
  }

  /// Replaces `rejected` with a fresh token; when it was already replaced,
  /// answers the newer one without refreshing again.
  func refresh(replacing rejected: String, through transport: any HTTPTransport) async throws -> ModelLoginRecord {
    if record.access != rejected { return record }
    if waiting != nil {
      return try await withCheckedThrowingContinuation { waiting?.append($0) }
    }
    waiting = []
    do {
      let fresh = try await exchange(through: transport)
      record = fresh
      finish(.success(fresh))
      return fresh
    } catch {
      finish(.failure(error))
      throw error
    }
  }

  private func exchange(through transport: any HTTPTransport) async throws -> ModelLoginRecord {
    let grant: OAuthTokenGrant
    switch record.provider {
    case .nvidiaNIM, .openRouter:
      throw AIError.service(
        ServiceFailure(status: 401, kind: "model_login", message: "Enter a new \(record.provider.title) API key.")
      )
    case .claude:
      grant = try await ClaudeSignIn.refresh(record.refresh, transport: transport)
    case .openai:
      guard let client = record.client else {
        throw AIError.service(
          ServiceFailure(status: 401, kind: "model_login", message: "Sign in to OpenAI again."))
      }
      grant = try await OpenAISignIn.refresh(record.refresh, client: client, transport: transport)
    case .devin:
      // A login that keeps a durable `cog_` key (a Devin team plan) mints its
      // own session tokens; one linked from the Devin CLI is relinked by the
      // app when the CLI renews it.
      guard DevinSessionMint.isAPIKey(record.refresh) else {
        throw AIError.service(
          ServiceFailure(
            status: 401, kind: "model_login",
            message: "Devin refused the session token: sign in again with `devin auth login`, then relink Devin."))
      }
      var minted = record
      minted.access = try await DevinSessionMint.mint(apiKey: record.refresh, transport: transport)
      minted.expires = .max
      minted.updated = milliseconds()
      try await rows.save(minted)
      return minted
    }
    var fresh = record
    fresh.access = grant.access
    fresh.refresh = grant.refresh
    fresh.expires = Int64(grant.expires.timeIntervalSince1970 * 1000)
    fresh.idToken = grant.idToken ?? fresh.idToken
    fresh.updated = milliseconds()
    try await rows.save(fresh)
    return fresh
  }

  private func finish(_ result: Result<ModelLoginRecord, any Error>) {
    let callers = waiting ?? []
    waiting = nil
    for caller in callers { caller.resume(with: result) }
  }

  private func milliseconds() -> Int64 { Int64(now().timeIntervalSince1970 * 1000) }
}
