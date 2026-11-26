/// Arguments of `harmony-tunnel-seen`: the agent on `device` is running.
public struct TunnelSeen: Codable, Sendable, Equatable {
  public var device: String
  public var at: Int64

  public init(device: String, at: Int64) {
    self.device = device
    self.at = at
  }
}
