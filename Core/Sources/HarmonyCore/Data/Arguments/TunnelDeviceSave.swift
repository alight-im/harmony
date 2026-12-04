/// Arguments of `harmony-tunnel-device-save`: a computer the account sets up
/// (docs/DATA.md, Tunnel).
public struct TunnelDeviceSave: Codable, Sendable, Equatable {
  public var device: String
  public var name: String
  public var platform: TunnelPlatform
  /// The SHA-256 of the agent's key, base64url.
  public var keyHash: String
  public var at: Int64
  /// True when the computer is the account's Cloud sandbox; nil otherwise.
  /// Saving a Cloud removes any other Cloud the account had, so the account
  /// has one (docs/DATA.md, Tunnel).
  public var cloud: Bool?

  public init(device: String, name: String, platform: TunnelPlatform, keyHash: String, at: Int64, cloud: Bool? = nil) {
    self.cloud = cloud
    self.device = device
    self.name = name
    self.platform = platform
    self.keyHash = keyHash
    self.at = at
  }
}
