/// What `harmony-cloud` answers: the account's Cloud computer, its sandbox's
/// state and its tunnel (docs/DATA.md, Where a conversation works).
public struct CloudComputer: Codable, Sendable, Equatable {
  /// What the person last asked for; nil before Cloud was first used.
  public var desired: CloudComputerDesire?
  public var state: CloudComputerState
  /// The ACS sandbox id, once made.
  public var sandbox: String?
  /// The Cloud's `tunnel_devices` id, once its tunnel has registered.
  public var device: String?
  /// When its tunnel last said it is running, in milliseconds since 1970.
  public var seen: Int64?
  public var error: String?
  public var updated: Int64?

  public init(record: CloudComputerRecord?, device: TunnelDeviceRecord?) {
    desired = record?.desired
    state = record?.state ?? .none
    sandbox = record?.sandbox
    self.device = device?.device
    seen = device?.seen
    error = record?.error
    updated = record?.updated
  }

  /// Whether the Cloud's tunnel has said it is running within the last minute.
  public func isOnline(at now: Int64) -> Bool {
    seen.map { now - $0 < TunnelDeviceRecord.onlineWindow } ?? false
  }
}
