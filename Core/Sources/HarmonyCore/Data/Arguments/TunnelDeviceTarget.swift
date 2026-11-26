/// Arguments naming one computer: `harmony-tunnel-device-delete` and
/// `harmony-tunnel-calls`.
public struct TunnelDeviceTarget: Codable, Sendable, Equatable {
  public var device: String

  public init(device: String) {
    self.device = device
  }
}
