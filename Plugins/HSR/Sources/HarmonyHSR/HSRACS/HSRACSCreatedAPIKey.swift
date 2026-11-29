// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A new API key and its token: the only time the token can be read.
public struct HSRACSCreatedAPIKey: Codable, Sendable, Equatable {
  /// The key's metadata.
  public var key: HSRACSAPIKey
  /// The bearer token; store it as a secret, never print it.
  public var token: String

  /// A CreatedAPIKey from its parts.
  public init(key: HSRACSAPIKey, token: String) {
    self.key = key
    self.token = token
  }
}
