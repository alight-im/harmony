import HarmonyCore

extension TunnelCallRecord {
  /// Whether the script is still queued or running.
  var isActive: Bool { state == .queued || state == .running }
}
