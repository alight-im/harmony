import AI
import Foundation
import HarmonyWorker

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Signs the requests Harmony serves with its own OpenRouter key, with the
/// keys of ACS secret `harmony-openrouter-key` in turn (``KeyFallback``).
///
/// It sits under ``ModelLoginTransport``, which is built with
/// ``placeholder`` as Harmony's key: a request that carries the placeholder
/// goes out with the newest key, then the next when OpenRouter refuses it.
/// Every other request, a login's own included, passes through unchanged.
/// The placeholder is not a secret and never leaves the server.
struct HarmonyOpenRouterKeyTransport: HTTPTransport {
  /// What ``ModelLoginTransport`` signs Harmony-served requests with.
  static let placeholder = "harmony-openrouter-key-from-acs-secrets"

  let base: any HTTPTransport
  let keys: KeyFallback

  init(base: any HTTPTransport, keys: ServerKeys) {
    self.base = base
    self.keys = KeyFallback(secret: .openRouter, keys: keys)
  }

  func open(_ request: URLRequest) async throws -> HTTPResponse {
    guard request.value(forHTTPHeaderField: "Authorization") == "Bearer " + Self.placeholder else {
      return try await base.open(request)
    }
    return try await keys.open(via: base) { key in
      var signed = request
      signed.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
      return signed
    }
  }
}
