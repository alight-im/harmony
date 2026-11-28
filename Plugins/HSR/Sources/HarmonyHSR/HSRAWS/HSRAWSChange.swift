// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// A submitted Route 53 change.
public struct HSRAWSChange: Codable, Sendable, Equatable {
  /// The change id.
  public var id: String
  /// `PENDING` until it reaches every name server, then `INSYNC`.
  public var status: String
  /// When it was submitted (ISO 8601).
  public var submittedAt: String?

  /// A Change from its parts.
  public init(id: String, status: String, submittedAt: String? = nil) {
    self.id = id
    self.status = status
    self.submittedAt = submittedAt
  }
}
