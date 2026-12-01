/// Arguments of `harmony-tunnel-seen`: the agent on `device` is running.
public struct TunnelSeen: Codable, Sendable, Equatable {
  public var device: String
  public var at: Int64
  /// The executables its installed Apps declare in `HostTools` that the
  /// computer has, and the ones it lacks (PLUGIN_ARCHITECTURE.md, Required
  /// host tools); nil from an agent that does not report them.
  public var hostTools: [String]?
  public var missingTools: [String]?

  public init(device: String, at: Int64, hostTools: [String]? = nil, missingTools: [String]? = nil) {
    self.hostTools = hostTools
    self.missingTools = missingTools
    self.device = device
    self.at = at
  }
}
