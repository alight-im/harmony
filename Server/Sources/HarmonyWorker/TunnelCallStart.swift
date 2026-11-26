import HarmonyCore

/// Arguments of `harmony-tunnel-call-start`: the queued call to add.
struct TunnelCallStart: Codable, Sendable {
  var record: TunnelCallRecord
}
