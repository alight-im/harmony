/// A fleet component's desired release.
public struct HSRACSRollout: Codable, Sendable, Equatable {
  /// Target component.
  public let component: String
  /// Requested release.
  public let release: String
  /// Target machines, or nil for all eligible machines.
  public let machines: [String]?
}
