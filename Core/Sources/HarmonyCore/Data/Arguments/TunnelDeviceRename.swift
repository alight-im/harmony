/// Arguments of `harmony-tunnel-device-rename`: a computer's new name.
public struct TunnelDeviceRename: Codable, Sendable, Equatable {
  public var device: String
  public var name: String

  public init(device: String, name: String) {
    self.device = device
    self.name = name
  }
}
