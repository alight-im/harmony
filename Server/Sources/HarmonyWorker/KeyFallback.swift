import AI
import Foundation
import Logging

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Sends a request with a secret's keys in turn: the newest first, and the
/// next only when the provider refuses the key as invalid (401 or 403).
///
/// Any other answer, a rate limit included, is returned as it is, so a busy
/// provider never burns through the old keys. A refused key is logged by its
/// fingerprint and secret, never by its value.
public struct KeyFallback: Sendable {
  /// The secret whose keys requests carry.
  public let secret: ServerSecret
  let keys: ServerKeys
  let logger: Logger

  /// Sends with the keys `keys` holds for `secret` as it is at each request.
  public init(secret: ServerSecret, keys: ServerKeys, logger: Logger = Logger(label: "harmony.secrets")) {
    self.secret = secret
    self.keys = keys
    self.logger = logger
  }

  /// The provider's answer to the request `signed` makes with a key.
  ///
  /// - Throws: ``ServerSecretsError/noKeys(name:)`` when the secret has no
  ///   key; the transport's or `signed`'s error otherwise.
  public func open(via transport: any HTTPTransport, _ signed: (String) throws -> URLRequest) async throws
    -> HTTPResponse
  {
    let list = keys.keys(of: secret).keys
    guard !list.isEmpty else { throw ServerSecretsError.noKeys(name: secret.name) }
    for (index, key) in list.enumerated() {
      let response = try await transport.open(try signed(key))
      let status = response.head.status
      guard status == 401 || status == 403 else { return response }
      let refused = SecretKeys.fingerprint(of: key)
      guard index + 1 < list.count else {
        logger.error(
          "\(secret.variable) key \(refused) was refused (HTTP \(status)) and no other key is left in ACS secret \(secret.name)")
        return response
      }
      // The refused answer is read to its end so the connection is released.
      var discarded = 0
      for try await chunk in response.body { discarded += chunk.count }
      logger.warning(
        """
        \(secret.variable) key \(refused) was refused (HTTP \(status)); \
        trying key \(SecretKeys.fingerprint(of: list[index + 1])) from ACS secret \(secret.name)
        """)
    }
    // The loop returns on the last key.
    throw ServerSecretsError.noKeys(name: secret.name)
  }
}
