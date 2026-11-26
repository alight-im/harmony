import Crypto
import CryptoExtras
import Foundation

/// Verifies the RS256 ID token a model provider's sign-in returns (OpenID
/// Connect), against the provider's published key set.
///
/// A token is accepted when its signature verifies, it has not expired (with
/// `leeway`), its `iss` is the provider, its `aud` names the client and its
/// `nonce` is the sign-in's. The answer is the token's email address.
public actor IDTokenVerifier {
  /// Clock drift allowed between the provider and this machine.
  public static let leeway: Int64 = 60

  private let issuer: String
  private let source: any ClerkKeySource
  private let now: @Sendable () -> Date
  private var keys: [String: _RSA.Signing.PublicKey] = [:]

  /// A verifier for tokens `issuer` signs with the keys at `keySet`.
  public init(issuer: String, keySet: URL, now: @escaping @Sendable () -> Date = Date.init) {
    self.init(issuer: issuer, source: ClerkKeySetEndpoint(url: keySet), now: now)
  }

  /// A verifier whose keys come from `source`.
  public init(issuer: String, source: any ClerkKeySource, now: @escaping @Sendable () -> Date = Date.init) {
    self.issuer = issuer
    self.source = source
    self.now = now
  }

  /// The email address `token` was issued for.
  ///
  /// - Throws: `IDTokenError` saying why the token is not accepted.
  public func email(in token: String, audience: String, nonce: String) async throws(IDTokenError) -> String {
    let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 3,
      let headerData = Data(base64URLEncoded: parts[0]),
      let claimsData = Data(base64URLEncoded: parts[1]),
      let signature = Data(base64URLEncoded: parts[2])
    else { throw .malformed }
    let header: Header
    let claims: IDTokenClaims
    do {
      header = try JSONDecoder().decode(Header.self, from: headerData)
      claims = try JSONDecoder().decode(IDTokenClaims.self, from: claimsData)
    } catch {
      throw .malformed
    }
    guard header.alg == "RS256" else { throw .unsupportedAlgorithm }
    let key = try await key(id: header.kid ?? "")
    let signed = Data(parts[0...1].joined(separator: ".").utf8)
    guard key.isValidSignature(
      _RSA.Signing.RSASignature(rawRepresentation: signature), for: SHA256.hash(data: signed),
      padding: .insecurePKCS1v1_5)
    else { throw .invalidSignature }
    guard let expiry = claims.exp, expiry + Self.leeway >= Int64(now().timeIntervalSince1970) else { throw .expired }
    guard claims.iss == issuer else { throw .wrongIssuer }
    guard claims.aud.contains(audience) else { throw .wrongAudience }
    guard claims.nonce == nonce else { throw .wrongNonce }
    guard let email = claims.email, !email.isEmpty else { throw .missingEmail }
    return email
  }

  private func key(id: String) async throws(IDTokenError) -> _RSA.Signing.PublicKey {
    if let key = keys[id] { return key }
    do {
      keys = try await source.signingKeys()
    } catch {
      throw .keysUnavailable
    }
    guard let key = keys[id] else { throw .unknownKey }
    return key
  }

  private struct Header: Decodable {
    let alg: String
    let kid: String?
  }
}
