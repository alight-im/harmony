import HarmonyCore

/// The arguments of `harmony-device-logs-printed`: the device log lines the
/// server has written to its log, to delete.
struct DeviceLogsPrinted: Codable, Sendable {
  var lines: [DeviceLogRecord.Key]
}
