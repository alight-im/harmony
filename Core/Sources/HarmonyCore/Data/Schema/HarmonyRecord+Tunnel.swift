import KwiftDB

extension TunnelDeviceRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = TunnelDeviceRecord
    public var owner: String
    public var device: String
    public init(owner: String, device: String) {
      self.owner = owner
      self.device = device
    }
    public var values: [Value] { [.text(owner), .text(device)] }
  }
  public static var table: HarmonyTable { .tunnelDevices }
  public var key: Key { Key(owner: owner, device: device) }
}

extension TunnelCallRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = TunnelCallRecord
    public var owner: String
    public var call: String
    public init(owner: String, call: String) {
      self.owner = owner
      self.call = call
    }
    public var values: [Value] { [.text(owner), .text(call)] }
  }
  public static var table: HarmonyTable { .tunnelCalls }
  public var key: Key { Key(owner: owner, call: call) }
}
