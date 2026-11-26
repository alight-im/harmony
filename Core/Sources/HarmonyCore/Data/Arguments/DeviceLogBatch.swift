/// The arguments of `harmony-device-log`: log lines one device sends at once.
public struct DeviceLogBatch: Codable, Sendable, Equatable {
  /// The device that logged them, as it names itself.
  public var device: String
  public var entries: [DeviceLogEntry]

  /// The most lines one batch may carry.
  public static let maximumEntries = 500

  public init(device: String, entries: [DeviceLogEntry]) {
    self.device = device
    self.entries = entries
  }
}
