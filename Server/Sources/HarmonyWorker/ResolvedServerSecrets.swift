/// What ``ServerSecrets/resolve(_:transport:logger:)`` read at start.
public struct ResolvedServerSecrets: Sendable {
  /// The environment the configuration reads: each secret variable holds its
  /// newest key, or is unset when the secret has none.
  public var environment: [String: String]
  /// Every secret's keys, kept current by `reload`.
  public let keys: ServerKeys
  /// Reads the secrets again on a timer; nil when they come from the
  /// environment.
  public let reload: ServerSecretsReload?
}
