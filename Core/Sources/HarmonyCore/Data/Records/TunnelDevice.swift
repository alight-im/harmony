/// What an app sees of a tunnel computer: ``TunnelDeviceRecord`` without its
/// key hash.
public struct TunnelDevice: Codable, Sendable, Equatable, Identifiable {
  public var device: String
  public var name: String
  public var platform: TunnelPlatform
  public var seen: Int64?
  public var created: Int64

  public var id: String { device }

  /// The machine id `on:` names it by (PLUGIN_ARCHITECTURE.md, Calls on
  /// another machine).
  public var machine: String { TunnelDeviceRecord.machine(of: device) }
  public init(_ record: TunnelDeviceRecord) {
    device = record.device
    name = record.name
    platform = record.platform
    seen = record.seen
    created = record.created
  }

  /// Whether the agent has said it is running within the last minute.
  public func isOnline(at now: Int64) -> Bool {
    seen.map { now - $0 < TunnelDeviceRecord.onlineWindow } ?? false
  }
}
