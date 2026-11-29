// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// One ACS region: every region is its own control plane, and identity is shared between them.
public struct HSRACSRegion: Codable, Sendable, Equatable {
  /// The region name, such as `us-east-1`; pass it as `region:`.
  public var name: String
  /// The region's control plane URL.
  public var controlPlane: String
  /// The region's Tessera Accounts URL, when it publishes one.
  public var accounts: String?
  /// When the control plane last published itself (ISO 8601).
  public var updatedAt: String?

  /// A Region from its parts.
  public init(
    name: String, controlPlane: String, accounts: String? = nil, updatedAt: String? = nil
  ) {
    self.name = name
    self.controlPlane = controlPlane
    self.accounts = accounts
    self.updatedAt = updatedAt
  }
}
