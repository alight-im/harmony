// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// One event of the audit trail: every authenticated request, allowed or denied.
public struct HSRACSAuditEvent: Codable, Sendable, Equatable {
  /// The event id.
  public var id: String
  /// When it happened (ISO 8601).
  public var at: String
  /// Who made the request.
  public var principal: String
  /// The IAM action, such as `compute:RunInstances`.
  public var action: String
  /// The resource ARN.
  public var resource: String
  /// `allow` or `deny`.
  public var decision: String
  /// The HTTP status answered.
  public var status: Int
  /// The client's address.
  public var remoteAddress: String?

  /// A AuditEvent from its parts.
  public init(
    id: String, at: String, principal: String, action: String, resource: String, decision:
    String, status: Int, remoteAddress: String? = nil
  ) {
    self.id = id
    self.at = at
    self.principal = principal
    self.action = action
    self.resource = resource
    self.decision = decision
    self.status = status
    self.remoteAddress = remoteAddress
  }
}
