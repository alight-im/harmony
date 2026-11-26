import Crypto
import Foundation

/// The random values one OAuth sign-in needs: a PKCE verifier with its S256
/// challenge, a `state` and a `nonce` (RFC 7636, OpenID Connect).
public struct PKCE: Sendable, Equatable {
  /// The secret the token exchange sends.
  public let verifier: String
  /// `BASE64URL(SHA256(verifier))`, sent with the authorize request.
  public let challenge: String
  /// What the callback must bring back unchanged.
  public let state: String
  /// What the ID token must carry.
  public let nonce: String

  /// Fresh values from the system's secure random source.
  public init() {
    self.init(verifier: Self.random(bytes: 32), state: Self.random(bytes: 24), nonce: Self.random(bytes: 24))
  }

  /// The values for a known verifier, state and nonce.
  public init(verifier: String, state: String, nonce: String) {
    self.verifier = verifier
    self.challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString
    self.state = state
    self.nonce = nonce
  }

  private static func random(bytes count: Int) -> String {
    var generator = SystemRandomNumberGenerator()
    return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }).base64URLEncodedString
  }
}
