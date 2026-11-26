/// One log line of a debug build, as `harmony-device-log` carries it.
public struct DeviceLogEntry: Codable, Sendable, Equatable {
  /// The line's id on its device: increasing in the order it logged them.
  public var entry: String
  /// The swift-log level: `trace` through `critical`.
  public var level: String
  /// The logger's label.
  public var label: String
  public var message: String
  /// The line's metadata as `key=value` pairs, or nil.
  public var metadata: String?
  /// When it was logged, in milliseconds since 1970.
  public var at: Int64

  public init(entry: String, level: String, label: String, message: String, metadata: String? = nil, at: Int64) {
    self.entry = entry
    self.level = level
    self.label = label
    self.message = message
    self.metadata = metadata
    self.at = at
  }
}
