// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A new API key and its token: the only time the token can be read.
public struct HSRTCSCreatedAPIKey: Codable, Sendable, Equatable {
  /// The key's metadata.
  public var key: HSRTCSAPIKey
  /// The bearer token; store it as a secret, never print it.
  public var token: String

  /// A CreatedAPIKey from its parts.
  public init(key: HSRTCSAPIKey, token: String) {
    self.key = key
    self.token = token
  }
}
