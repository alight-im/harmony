// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An SSM parameter. A `SecureString`'s value is nil unless it was read with `decrypt: true`.
public struct HSRAWSParameter: Codable, Sendable, Equatable {
  /// Its name.
  public var name: String
  /// `String`, `StringList` or `SecureString`.
  public var type: String
  /// Its value; nil for a `SecureString` not decrypted.
  public var value: String?
  /// Its version.
  public var version: Int?
  /// When it last changed.
  public var lastModified: String?

  /// A Parameter from its parts.
  public init(
    name: String, type: String, value: String? = nil, version: Int? = nil, lastModified: String?
    = nil
  ) {
    self.name = name
    self.type = type
    self.value = value
    self.version = version
    self.lastModified = lastModified
  }
}
