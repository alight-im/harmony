import Crypto
import CryptoExtras
import Foundation

/// Verifies Clerk session tokens: RS256 JWTs signed with one of the
/// instance's keys and issued by its Frontend API.
///
/// A token is accepted when its signature verifies, it has not expired, its
/// `nbf` has been reached (both with `leeway`), its `iss` is the instance, its
/// session is not pending, and its `sub` is a Clerk user id. The account is
/// that user id.
///
/// Keys are fetched on first use. A token naming an unknown key refetches the
/// key set, at most once per `refetchInterval`, so rotated keys are picked up
/// without letting bad tokens hammer Clerk.
public actor ClerkSessionVerifier {
  /// Clock drift allowed between Clerk and this machine.
  public static let leeway: Duration = .seconds(10)
  /// The shortest time between two key set fetches.
  public static let refetchInterval: Duration = .seconds(60)

  private let issuer: ClerkIssuer
  private let source: any ClerkKeySource
  private let now: @Sendable () -> Date
  private var keys: [String: _RSA.Signing.PublicKey] = [:]
  private var lastFetch: ContinuousClock.Instant?

  /// A verifier for `issuer`'s tokens.
  ///
  /// - Parameters:
  ///   - issuer: The Clerk instance.
  ///   - source: Where its signing keys come from; by default its published
  ///     key set.
  ///   - now: The current wall-clock time, for `exp` and `nbf`.
  public init(
    issuer: ClerkIssuer,
    source: (any ClerkKeySource)? = nil,
    now: @escaping @Sendable () -> Date = Date.init
  ) {
    self.issuer = issuer
    self.source = source ?? ClerkKeySetEndpoint(issuer: issuer)
    self.now = now
  }

  /// The Clerk user id `token` signs in as.
  ///
  /// - Throws: `ClerkTokenError` saying why the token is not accepted.
  public func account(for token: String) async throws(ClerkTokenError) -> String {
    let parsed = try SessionToken(token)
    guard parsed.header.alg == "RS256" else { throw .unsupportedAlgorithm }
    let key = try await key(id: parsed.header.kid ?? "")
    let signature = _RSA.Signing.RSASignature(rawRepresentation: parsed.signature)
    guard key.isValidSignature(signature, for: SHA256.hash(data: parsed.signedPart), padding: .insecurePKCS1v1_5) else {
      throw .invalidSignature
    }
    try check(parsed.claims)
    return parsed.claims.sub ?? ""
  }

  private func check(_ claims: SessionToken.Claims) throws(ClerkTokenError) {
    let now = Int64(now().timeIntervalSince1970)
    let leeway = Self.leeway.components.seconds
    guard let expiry = claims.exp, expiry + leeway >= now else { throw .expired }
    if let notBefore = claims.nbf, notBefore - leeway > now { throw .notYetValid }
    guard claims.iss == issuer.claim else { throw .wrongIssuer }
    guard claims.sts != "pending" else { throw .pendingSession }
    guard let subject = claims.sub, Self.isUserID(subject) else { throw .invalidSubject }
  }

  private func key(id: String) async throws(ClerkTokenError) -> _RSA.Signing.PublicKey {
    if let key = keys[id] { return key }
    let clock = ContinuousClock()
    if let lastFetch, clock.now - lastFetch < Self.refetchInterval { throw .unknownKey }
    // Marked before the fetch, so tokens arriving meanwhile do not fetch again.
    lastFetch = clock.now
    do {
      keys = try await source.signingKeys()
    } catch {
      throw .keysUnavailable
    }
    guard let key = keys[id] else { throw .unknownKey }
    return key
  }

  /// Clerk user ids are short and use only letters, digits and `_`.
  private static func isUserID(_ id: String) -> Bool {
    (1...64).contains(id.count) && id.allSatisfy { ($0.isASCII && $0.isLetter) || ($0.isASCII && $0.isNumber) || $0 == "_" }
  }
}
