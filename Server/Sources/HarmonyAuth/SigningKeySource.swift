import CryptoExtras

/// Where a verifier gets an outside identity provider's RSA signing keys.
public protocol SigningKeySource: Sendable {
  /// The provider's current RSA signing keys, by key id (`kid`).
  func signingKeys() async throws -> [String: _RSA.Signing.PublicKey]
}
