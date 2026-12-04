import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// One computer in Settings > Tunnel: its name, whether its agent is
/// running, and whether it is this one.
struct TunnelDeviceRow: View {
  let device: TunnelDevice
  let isOnline: Bool
  let isThisComputer: Bool

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: device.platform == .macOS ? "laptopcomputer" : "desktopcomputer")
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 2) {
        Text(isThisComputer ? "\(device.name) (this Mac)" : device.name)
        Text(isOnline ? "Online" : "Offline")
          .font(.alightDetail)
          .foregroundStyle(.secondary)
      }
      Spacer()
      Circle()
        .fill(isOnline ? Color.green : Color.secondary.opacity(0.4))
        .frame(width: 8, height: 8)
    }
  }
}
