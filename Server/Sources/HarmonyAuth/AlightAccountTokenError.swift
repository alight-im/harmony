/// Why an Alight Account access token was not accepted.
public enum AlightAccountTokenError: Error, Sendable, Equatable {
  /// The token is not three base64url parts with JSON header and claims.
  case malformed
  /// The header names an algorithm other than RS256.
  case unsupportedAlgorithm
  /// No signing key of the pool has the header's key id.
  case unknownKey
  /// The signature does not verify with the key.
  case invalidSignature
  /// `exp` has passed.
  case expired
  /// `iss` is not the pool.
  case wrongIssuer
  /// `token_use` is not `access`: an ID or refresh token was sent.
  case notAnAccessToken
  /// `client_id` is not an app client Harmony accepts.
  case wrongClient
  /// `sub` is missing or empty.
  case invalidSubject
  /// The pool's key set could not be fetched.
  case keysUnavailable
}
