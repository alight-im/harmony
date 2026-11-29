import Foundation
import HarmonyClient
import HarmonyCore

/// A `--device` argument: a tunnel computer's id, the start of one, its
/// six-letter machine id or its name (case-insensitive).
struct TunnelDeviceReference: Sendable {
  var text: String

  /// The one computer `text` names.
  func resolve(on connection: HarmonyConnection) async throws -> TunnelDevice {
    let devices = try await connection.tunnelDevices().synced()
    let found = devices.first { $0.device == text || $0.machine == text }
      ?? devices.first { $0.name.caseInsensitiveCompare(text) == .orderedSame }
      ?? devices.first { $0.device.hasPrefix(text) }
    guard let found else { throw AccountFailure.noDevice(text) }
    return found
  }
}

extension TunnelDevice {
  /// One line: id, machine id, platform, online state and name.
  func summaryLine(at now: Int64) -> String {
    let state = seen.map { now - $0 < 60_000 ? "online" : "seen \($0.timestampText)" } ?? "never seen"
    return "\(device)  \(machine)  \(platform.rawValue)  \(state)  \(name)"
  }
}

extension TunnelCallRecord {
  /// The call's header line and its script, command or patch, then its output.
  var transcriptText: String {
    var lines = ["── \(input.tool) \(call) \(state.rawValue) \(created.timestampText)  device \(device)  folder \(folder)"
      + (conversation.isEmpty ? "" : "  conversation \(conversation)")]
    if let script = input.script { lines.append("script:\n\(script)") }
    if let command = input.command { lines.append("command:\n\(command)") }
    if let patch = input.patch { lines.append("patch:\n\(patch)") }
    if let loaded, !loaded.isEmpty { lines.append("loaded: \(loaded.joined(separator: ", "))") }
    if let output { lines.append("output:\n\(output)") }
    return lines.joined(separator: "\n")
  }
}

/// Now, in the milliseconds since 1970 the data uses.
func millisecondsNow() -> Int64 { HarmonyConnection.millisecondsNow() }
