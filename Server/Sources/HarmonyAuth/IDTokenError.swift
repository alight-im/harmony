/// Why an ID token from a model provider's sign-in was not accepted.
public enum IDTokenError: Error, Sendable, Equatable {
  /// The token is not three base64url parts with JSON header and claims.
  case malformed
  /// The header names an algorithm other than RS256.
  case unsupportedAlgorithm
  /// No key of the provider's key set has the header's key id.
  case unknownKey
  /// The signature does not verify with the key.
  case invalidSignature
  /// `exp` is missing or has passed.
  case expired
  /// `iss` is not the provider.
  case wrongIssuer
  /// `aud` does not name the client.
  case wrongAudience
  /// `nonce` is not the sign-in's.
  case wrongNonce
  /// The token names no email address.
  case missingEmail
  /// The provider's key set could not be fetched.
  case keysUnavailable
}
