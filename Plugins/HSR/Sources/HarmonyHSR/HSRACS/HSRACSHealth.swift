/// Regional health and maintenance as reported by ACS.
public struct HSRACSHealth: Codable, Sendable, Equatable {
  /// The service responding.
  public let service: String
  /// Whether this service reports itself healthy.
  public let ok: Bool
  /// Serving region, when available.
  public let region: String?
  /// Running release identifier.
  public let release: String?
  /// Certificate expiry as Unix seconds.
  public let certificateNotAfter: Double?
  /// Remaining lifetime in seconds.
  public let certificateValidSeconds: Double?
  /// Whether the new certificate still needs to be loaded.
  public let certificateRestartPending: Bool?
  /// Maintenance steps that most recently failed.
  public let maintenanceFailedSteps: [String]?
  /// Maintenance steps no longer making progress.
  public let maintenanceStuckSteps: [String]?
}
