/// Arguments of `harmony-tunnel-seen`: the agent on `device` is running.
public struct TunnelSeen: Codable, Sendable, Equatable {
  public var device: String
  public var at: Int64
  /// The executables its installed Apps declare in `HostTools` that the
  /// computer has, and the ones it lacks (PLUGIN_ARCHITECTURE.md, Required
  /// host tools); nil from an agent that does not report them.
  public var hostTools: [String]?
  public var missingTools: [String]?
  /// True from an agent that can give a conversation a mount of its own
  /// (docs/DATA.md, Mounts); nil from one that cannot.
  public var mounts: Bool?
  /// True from an agent which holds a Bot's calls to what a Bot may do
  /// (docs/DATA.md, Bots); nil from one which does not.
  public var limitsBots: Bool?
  /// True from an agent that can reach custom endpoints (docs/apps Data,
  /// Custom endpoints); nil from one which cannot.
  public var customEndpoints: Bool?
  /// The mounts it kept when their chats were deleted, each with why.
  public var keptMounts: [String]?

  public init(
    device: String, at: Int64, hostTools: [String]? = nil, missingTools: [String]? = nil, mounts: Bool? = nil,
    keptMounts: [String]? = nil, limitsBots: Bool? = nil, customEndpoints: Bool? = nil
  ) {
    self.customEndpoints = customEndpoints
    self.limitsBots = limitsBots
    self.mounts = mounts
    self.keptMounts = keptMounts
    self.hostTools = hostTools
    self.missingTools = missingTools
    self.device = device
    self.at = at
  }
}
