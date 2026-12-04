import AlightDelegation
import Crypto
import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Verifies Alight delegation tokens (`adt1.…`) that hook sessions sign in
/// with (docs/HOOKS.md, Transport), offline against Alight Account's
/// delegation keys, refetched at most once a minute when an unknown key id
/// appears.
public actor HookTokenVerifier {
  /// `ALIGHT_DELEGATION_KEYS_URL`: the control plane's `v1/delegation/keys`.
  public nonisolated let keysURL: URL
  /// `HARMONY_HOOK_CALLERS`: each registered calling service and the origins
  /// it takes results on.
  public nonisolated let callers: [String: [String]]
  private let fetch: @Sendable (URL) async throws -> String
  private let now: @Sendable () -> Date
  private var keys: [String: Curve25519.Signing.PublicKey] = [:]
  private var lastFetch: ContinuousClock.Instant?

  public static let refetchInterval: Duration = .seconds(60)

  public init(
    keysURL: URL, callers: [String: [String]], now: @escaping @Sendable () -> Date = Date.init,
    fetch: @escaping @Sendable (URL) async throws -> String = HookTokenVerifier.download
  ) {
    self.keysURL = keysURL
    self.callers = callers
    self.fetch = fetch
    self.now = now
  }

  /// `cairn=https://cairn.example,https://cairn-2.example;other=…`.
  public static func callers(from text: String) -> [String: [String]] {
    text.split(separator: ";").reduce(into: [:]) { table, entry in
      let halves = entry.split(separator: "=", maxSplits: 1)
      guard halves.count == 2 else { return }
      table[String(halves[0]).trimmingCharacters(in: .whitespaces)] = halves[1].split(separator: ",").map {
        String($0).trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      }
    }
  }

  /// The token's claims and its caller's callback origins.
  public func verify(_ token: String) async throws -> (claims: DelegationClaims, callbackOrigins: [String]) {
    let unverified = try DelegationToken.unverifiedClaims(of: token)
    if keys[unverified.keyID] == nil { try await refresh() }
    let claims = try DelegationToken.verify(token, audience: "harmony", keys: keys, now: now())
    guard let origins = callers[claims.actor] else { throw HookTokenRefusal.unregisteredCaller(claims.actor) }
    return (claims, origins)
  }

  private func refresh() async throws {
    let clock = ContinuousClock()
    if let lastFetch, clock.now - lastFetch < Self.refetchInterval { return }
    lastFetch = clock.now
    keys = try DelegationKeySet(listing: try await fetch(keysURL)).keys
  }

  public static let download: @Sendable (URL) async throws -> String = { url in
    let (data, response) = try await URLSession.shared.data(from: url)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
      throw HookTokenRefusal.keysNotDownloaded(from: url, status: (response as? HTTPURLResponse)?.statusCode)
    }
    return String(decoding: data, as: UTF8.self)
  }
}

/// Why a hook token was refused.
public enum HookTokenRefusal: Error, Sendable, CustomStringConvertible {
  /// The token's actor is not one of the configured hook callers.
  case unregisteredCaller(String)
  /// The delegation keys did not download.
  case keysNotDownloaded(from: URL, status: Int?)

  public var description: String {
    switch self {
    case .unregisteredCaller(let actor): "\(actor) is not a registered hook caller"
    case .keysNotDownloaded(let url, let status):
      "the delegation keys did not download from \(url) (status \(status.map(String.init) ?? "none"))"
    }
  }
}
