// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One TCS region: every region is its own control plane, and identity is shared between them.
public struct HSRTCSRegion: Codable, Sendable, Equatable {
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
