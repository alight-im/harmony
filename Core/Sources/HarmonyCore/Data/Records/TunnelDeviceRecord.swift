/// One row of the `tunnel_devices` table: a computer the account set up to
/// run Work's tools (docs/DATA.md, Tunnel).
///
/// It holds the key's hash, so no query answers it whole;
/// `harmony-tunnel-devices` answers ``TunnelDevice``.
public struct TunnelDeviceRecord: Codable, Sendable, Equatable {
  /// How long after its last `seen` a device still counts as online, in
  /// milliseconds.
  public static let onlineWindow: Int64 = 60_000

  public var owner: String
  public var device: String
  /// The computer's name, as the person sees it.
  public var name: String
  public var platform: TunnelPlatform
  /// The SHA-256 of the agent's key, base64url.
  public var keyHash: String
  /// When the agent last said it is running, in milliseconds since 1970;
  /// nil before the first time.
  public var seen: Int64?
  public var created: Int64
  /// The declared host tools the computer has and lacks, from its last
  /// heartbeat (PLUGIN_ARCHITECTURE.md, Required host tools); nil before
  /// its agent reported them.
  public var hostTools: [String]?
  public var missingTools: [String]?
  /// True when the computer is the account's Cloud: its own ACS Sandbox
  /// running the standalone tunnel (docs/DATA.md, Where a conversation
  /// works); nil for every other computer.
  public var cloud: Bool?
  /// Whether its agent makes mounts, from its last heartbeat, and the ones
  /// it kept, each with why (docs/DATA.md, Mounts).
  public var mounts: Bool?
  public var keptMounts: [String]?
  /// Whether its agent limits what a Bot may do there, from its last
  /// heartbeat: a Bot is given no other computer (docs/DATA.md, Bots).
  public var limitsBots: Bool?

  /// Whether its agent reaches custom endpoints, from its last heartbeat.
  public var customEndpoints: Bool?

  public init(
    owner: String, device: String, name: String, platform: TunnelPlatform, keyHash: String,
    seen: Int64? = nil, created: Int64, hostTools: [String]? = nil, missingTools: [String]? = nil,
    cloud: Bool? = nil, mounts: Bool? = nil, keptMounts: [String]? = nil,
    limitsBots: Bool? = nil, customEndpoints: Bool? = nil
  ) {
    self.customEndpoints = customEndpoints
    self.limitsBots = limitsBots
    self.mounts = mounts
    self.keptMounts = keptMounts
    self.cloud = cloud
    self.hostTools = hostTools
    self.missingTools = missingTools
    self.owner = owner
    self.device = device
    self.name = name
    self.platform = platform
    self.keyHash = keyHash
    self.seen = seen
    self.created = created
  }

  /// Whether the agent has said it is running within the last minute.
  /// The machine id `on:` names it by (PLUGIN_ARCHITECTURE.md, Calls on
  /// another machine).
  public var machine: String { Self.machine(of: device) }

  /// Six lowercase letters and digits derived from `device`: FNV-1a 64 of
  /// its UTF-8 in base 36, the last six digits (docs/DATA.md,
  /// `tunnel_devices`).
  public static func machine(of device: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in device.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0000_0100_0000_01b3
    }
    let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
    var result = ""
    for _ in 0..<6 {
      result.insert(digits[Int(hash % 36)], at: result.startIndex)
      hash /= 36
    }
    return result
  }

  public func isOnline(at now: Int64) -> Bool {
    seen.map { now - $0 < Self.onlineWindow } ?? false
  }

  /// Whether the computer is the account's Cloud.
  public var isCloud: Bool { cloud == true }
}
