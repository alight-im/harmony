/// Why a Clerk session token was not accepted.
public enum ClerkTokenError: Error, Sendable, Equatable {
  /// The token is not three base64url parts with JSON header and claims.
  case malformed
  /// The header names an algorithm other than RS256.
  case unsupportedAlgorithm
  /// No signing key of the instance has the header's key id.
  case unknownKey
  /// The signature does not verify with the key.
  case invalidSignature
  /// `exp` has passed.
  case expired
  /// `nbf` has not been reached.
  case notYetValid
  /// `iss` is not this instance.
  case wrongIssuer
  /// The session is still pending (`sts` is `pending`), e.g. awaiting a
  /// second factor.
  case pendingSession
  /// `sub` is missing or not a Clerk user id.
  case invalidSubject
  /// The instance's key set could not be fetched.
  case keysUnavailable
}
