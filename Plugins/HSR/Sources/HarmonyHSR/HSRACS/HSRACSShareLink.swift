// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// An expiring, HMAC-signed public link to a vault file's newest version: the signature is the
/// credential.
public struct HSRACSShareLink: Codable, Sendable, Equatable {
  /// The link; anyone holding it can read the file until it expires.
  public var url: String
  /// When it expires, as `acs` prints it.
  public var expires: String

  /// A ShareLink from its parts.
  public init(url: String, expires: String) {
    self.url = url
    self.expires = expires
  }
}
