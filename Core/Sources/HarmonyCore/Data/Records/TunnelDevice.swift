/// What an app sees of a tunnel computer: ``TunnelDeviceRecord`` without its
/// key hash.
public struct TunnelDevice: Codable, Sendable, Equatable, Identifiable {
  public var device: String
  public var name: String
  public var platform: TunnelPlatform
  public var seen: Int64?
  public var created: Int64
  /// The declared host tools it has and lacks (PLUGIN_ARCHITECTURE.md,
  /// Required host tools); nil before its agent reported them.
  public var hostTools: [String]?
  public var missingTools: [String]?
  /// True when the computer is the account's Cloud (docs/DATA.md, Where a
  /// conversation works); nil for every other computer.
  public var cloud: Bool?
  /// The mounts it kept when their chats were deleted, each with why
  /// (docs/DATA.md, Mounts).
  public var keptMounts: [String]?
  /// Whether a Bot may be given this computer (``TunnelDeviceRecord/limitsBots``).
  public var limitsBots: Bool?

  public var id: String { device }

  /// Whether the computer is the account's Cloud.
  public var isCloud: Bool { cloud == true }

  /// The machine id `on:` names it by (PLUGIN_ARCHITECTURE.md, Calls on
  /// another machine).
  public var machine: String { TunnelDeviceRecord.machine(of: device) }
  public init(_ record: TunnelDeviceRecord) {
    device = record.device
    name = record.name
    platform = record.platform
    seen = record.seen
    created = record.created
    hostTools = record.hostTools
    missingTools = record.missingTools
    cloud = record.cloud
    keptMounts = record.keptMounts
    limitsBots = record.limitsBots
  }

  /// Whether the agent has said it is running within the last minute.
  public func isOnline(at now: Int64) -> Bool {
    seen.map { now - $0 < TunnelDeviceRecord.onlineWindow } ?? false
  }
}
