/// One machine's progress toward a component release.
public struct HSRACSReport: Codable, Sendable, Equatable {
  /// Reporting machine.
  public let machine: String
  /// Component being updated.
  public let component: String
  /// Release being installed.
  public let release: String
  /// Last reported phase.
  public let state: String
  /// Further information from the machine.
  public let detail: String?
  /// Report time in ISO 8601.
  public let updated: String
}
