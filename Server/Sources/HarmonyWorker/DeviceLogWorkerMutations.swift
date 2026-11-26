import HarmonyCore

/// The body of `harmony-device-logs-printed`.
enum DeviceLogWorkerMutations {
  /// Deletes the lines the server has logged; a line already gone is skipped.
  static func deletePrinted(_ rows: HarmonyRows, _ printed: DeviceLogsPrinted) async throws {
    for line in printed.lines { try await rows.remove(line) }
  }
}
