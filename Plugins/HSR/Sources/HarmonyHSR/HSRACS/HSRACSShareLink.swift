// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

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
