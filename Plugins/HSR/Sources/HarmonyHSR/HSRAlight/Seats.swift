/// The directory list to open.
public enum HSRAlightSeatKind: String, Codable, Sendable {
  case person
  case agent
  case service
}

/// One seat in an organization. Identity and credential references are omitted.
public struct HSRAlightSeat: Codable, Equatable, Sendable {
  /// The seat ID is also the cursor for the next page.
  public let id: String
  /// The ID of the organization holding the seat.
  public let organization: String
  /// The selected directory list.
  public let kind: HSRAlightSeatKind
  /// Untrusted display name.
  public let name: String
  /// The role assigned by the organization.
  public let role: String
  /// The seat's active or suspended state.
  public let state: String

  /// Construct a directory result.
  public init(id: String, organization: String, kind: HSRAlightSeatKind, name: String, role: String, state: String) {
    self.id = id
    self.organization = organization
    self.kind = kind
    self.name = name
    self.role = role
    self.state = state
  }
}
