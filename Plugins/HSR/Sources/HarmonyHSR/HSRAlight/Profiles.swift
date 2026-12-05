/// A signed-in identity. No credentials or contact details are included.
public struct HSRAlightProfile: Codable, Equatable, Sendable {
  /// Stable profile ID for switchAccount, logout and organizations.
  public let id: String
  /// The tunnel's Alight deployment.
  public let environment: String
  /// The organization for a Work profile, absent for a personal profile.
  public let organization: String?
  /// Whether clients that omit a profile use this account.
  public let isDefault: Bool

  /// Construct a public profile summary.
  public init(id: String, environment: String, organization: String?, isDefault: Bool) {
    self.id = id
    self.environment = environment
    self.organization = organization
    self.isDefault = isDefault
  }
}

/// One organization and the selected profile's seat.
public struct HSRAlightMembership: Codable, Equatable, Sendable {
  /// Organization ID and continuation cursor.
  public let id: String
  /// Organization handle without an @.
  public let handle: String
  /// Organization display name.
  public let name: String
  /// Organization service tier.
  public let tier: String
  /// ID of this user's seat.
  public let seat: String
  /// Role assigned by the organization.
  public let role: String
  /// Seat status, which may include suspension.
  public let state: String

  /// Construct a membership summary.
  public init(id: String, handle: String, name: String, tier: String, seat: String, role: String, state: String) {
    self.id = id
    self.handle = handle
    self.name = name
    self.tier = tier
    self.seat = seat
    self.role = role
    self.state = state
  }
}
