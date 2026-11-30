import HarmonyCore
import SwiftUI

/// The executables an App runs on the person's computers, each with the
/// computers that reported it missing (PLUGIN_ARCHITECTURE.md, Required
/// host tools): the App's calls fail on those until it is installed.
struct PluginHostToolsList: View {
  let tools: [String]
  let devices: [TunnelDevice]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(tools, id: \.self) { tool in
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          let lacking = missing(tool)
          Image(systemName: lacking.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(lacking.isEmpty ? Color.green : Color.orange)
          VStack(alignment: .leading, spacing: 2) {
            Text(tool).font(.body.monospaced())
            Text(status(lacking, found: devices.filter { $0.hostTools?.contains(tool) == true }))
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
        .accessibilityElement(children: .combine)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The computers whose last report lacks `tool`.
  private func missing(_ tool: String) -> [TunnelDevice] {
    devices.filter { $0.missingTools?.contains(tool) == true }
  }

  private func status(_ lacking: [TunnelDevice], found: [TunnelDevice]) -> String {
    var parts: [String] = []
    if !lacking.isEmpty {
      parts.append("Missing on " + lacking.map(\.name).joined(separator: ", ") + ": install it there to use this App.")
    }
    if !found.isEmpty { parts.append("Installed on " + found.map(\.name).joined(separator: ", ") + ".") }
    return parts.isEmpty ? "Needed on each computer that runs this App." : parts.joined(separator: " ")
  }
}
