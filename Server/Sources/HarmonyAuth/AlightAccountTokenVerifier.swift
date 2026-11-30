import Crypto
import CryptoExtras
import Foundation

/// Verifies Alight Account access tokens: RS256 JWTs the Cognito user pool
/// signs with one of its published keys.
///
/// A token is accepted when its signature verifies, it has not expired (with
/// `leeway`), its `iss` is the pool, its `token_use` is `access` and its
/// `client_id` — an access token's audience — is one of the pool's accepted
/// app clients. The answer is the person's Cognito subject.
///
/// Keys are fetched on first use. A token naming an unknown key refetches the
/// key set, at most once per `refetchInterval`, so rotated keys are picked up
/// without letting bad tokens hammer Cognito.
public actor AlightAccountTokenVerifier {
  /// Clock drift allowed between Cognito and this machine.
  public static let leeway: Duration = .seconds(10)
  /// The shortest time between two key set fetches.
  public static let refetchInterval: Duration = .seconds(60)

  public nonisolated let pool: AlightAccountPool
  private let source: any ClerkKeySource
  private let now: @Sendable () -> Date
  private var keys: [String: _RSA.Signing.PublicKey] = [:]
  private var lastFetch: ContinuousClock.Instant?

  /// A verifier for `pool`'s tokens.
  ///
  /// - Parameters:
  ///   - pool: The user pool and its accepted clients.
  ///   - source: Where its signing keys come from; by default its published
  ///     key set.
  ///   - now: The current wall-clock time, for `exp`.
  public init(
    pool: AlightAccountPool,
    source: (any ClerkKeySource)? = nil,
    now: @escaping @Sendable () -> Date = Date.init
  ) {
    self.pool = pool
    self.source = source ?? ClerkKeySetEndpoint(url: pool.keySetURL)
    self.now = now
  }

  /// The Cognito subject `token` signs in as.
  ///
  /// - Throws: `AlightAccountTokenError` saying why the token is not accepted.
  public func subject(for token: String) async throws(AlightAccountTokenError) -> String {
    try await identity(for: token).subject
  }

  /// The person `token` signs in as: their Cognito subject and the Alight
  /// programs its `alight:programs` claim carries (infrastructure/
  /// alight-cloud-services/docs/PROGRAMS.md), signed by Cognito like `sub`.
  public func identity(for token: String) async throws(AlightAccountTokenError) -> AlightAccountIdentity {
    let parsed = try ParsedToken(token)
    guard parsed.header.alg == "RS256" else { throw .unsupportedAlgorithm }
    let key = try await key(id: parsed.header.kid ?? "")
    let signature = _RSA.Signing.RSASignature(rawRepresentation: parsed.signature)
    guard key.isValidSignature(signature, for: SHA256.hash(data: parsed.signedPart), padding: .insecurePKCS1v1_5) else {
      throw .invalidSignature
    }
    let claims = parsed.claims
    guard let expiry = claims.exp, expiry + Self.leeway.components.seconds >= Int64(now().timeIntervalSince1970) else {
      throw .expired
    }
    guard claims.iss == pool.claim else { throw .wrongIssuer }
    guard claims.tokenUse == "access" else { throw .notAnAccessToken }
    guard let client = claims.clientID, pool.clientIDs.contains(client) else { throw .wrongClient }
    guard let subject = claims.sub, !subject.isEmpty, subject.utf8.count <= 128 else { throw .invalidSubject }
    let programs = (claims.programs ?? "").split(separator: " ").map(String.init).sorted()
    return AlightAccountIdentity(subject: subject, programs: programs)
  }

  private func key(id: String) async throws(AlightAccountTokenError) -> _RSA.Signing.PublicKey {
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

  /// The parts of an access token the verifier checks.
  private struct ParsedToken {
    struct Header: Decodable {
      let alg: String
      let kid: String?
    }

    struct Claims: Decodable {
      let sub: String?
      let iss: String?
      let exp: Int64?
      let tokenUse: String?
      let clientID: String?
      let programs: String?

      enum CodingKeys: String, CodingKey {
        case sub, iss, exp, tokenUse = "token_use", clientID = "client_id", programs = "alight:programs"
      }
    }

    let header: Header
    let claims: Claims
    let signedPart: Data
    let signature: Data

    init(_ text: String) throws(AlightAccountTokenError) {
      let parts = text.split(separator: ".", omittingEmptySubsequences: false)
      guard parts.count == 3,
        let header = Data(base64URLEncoded: String(parts[0])),
        let claims = Data(base64URLEncoded: String(parts[1])),
        let signature = Data(base64URLEncoded: String(parts[2]))
      else { throw .malformed }
      do {
        self.header = try JSONDecoder().decode(Header.self, from: header)
        self.claims = try JSONDecoder().decode(Claims.self, from: claims)
      } catch {
        throw .malformed
      }
      self.signedPart = Data(parts[0...1].joined(separator: ".").utf8)
      self.signature = signature
    }
  }
}
