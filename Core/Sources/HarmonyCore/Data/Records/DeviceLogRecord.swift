/// One row of the `device_logs` table: a log line a debug build of an app
/// sent to the server.
///
/// Server-only: no query reads it, so it never syncs back to a device. The
/// server writes each row to its own log and deletes it (docs/DATA.md,
/// Device logs).
public struct DeviceLogRecord: Codable, Sendable, Equatable {
  public var owner: String
  /// The device that logged it, as it names itself.
  public var device: String
  /// The line's id on that device, in the order the device logged its lines.
  public var entry: String
  /// The swift-log level: `trace` through `critical`.
  public var level: String
  /// The logger's label, such as `harmony.client`.
  public var label: String
  public var message: String
  /// The line's metadata as `key=value` pairs, or nil.
  public var metadata: String?
  /// When the device logged it, in milliseconds since 1970.
  public var at: Int64

  public init(owner: String, device: String, entry: DeviceLogEntry) {
    self.owner = owner
    self.device = device
    self.entry = entry.entry
    level = entry.level
    label = entry.label
    message = entry.message
    metadata = entry.metadata
    at = entry.at
  }
}
