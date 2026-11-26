import HarmonyClient
import HarmonyCore
import SwiftUI

/// Above a new Work chat's composer: where its tools run, and in which folder.
///
/// Reads the folders from the app's ``AppModel/workFolders`` and keeps the pick
/// in ``AppModel/workFolder``; the computer is the server (Cloud) or one of
/// the account's tunnel devices (docs/DATA.md, Tunnel).
struct WorkContextBar: View {
  @Environment(AppModel.self) private var app
  @State private var isPickingFolder = false

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      Menu {
        Button {
          choose(device: nil)
        } label: {
          Label("Cloud", systemImage: app.workDevice == nil ? "checkmark" : "cloud")
        }
        ForEach(app.tunnelDevices.devices) { device in
          Button {
            choose(device: device.device)
          } label: {
            Label(device.name, systemImage: app.workDevice == device.device ? "checkmark" : "laptopcomputer")
          }
        }
      } label: {
        if let device = app.workDevice.flatMap(app.tunnelDevices.device) {
          row(icon: "laptopcomputer", title: device.name)
        } else {
          row(icon: "cloud", title: "Cloud")
        }
      }

      Menu {
        ForEach(app.workFolders.folders(on: app.workDevice)) { folder in
          Button {
            app.workFolder = folder.path
          } label: {
            Label(
              (folder.path as NSString).lastPathComponent,
              systemImage: app.workFolder == folder.path ? "checkmark" : "folder")
          }
        }
        Button {
          isPickingFolder = true
        } label: {
          Label("Add new folder", systemImage: "plus")
        }
      } label: {
        // Chat or Work is the title's choice; here there are only folders.
        row(icon: "folder", title: app.workFolder.map { ($0 as NSString).lastPathComponent } ?? "Choose folder")
      }
    }
    .buttonStyle(.plain)
    .tint(.secondary)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 24)
    .sheet(isPresented: $isPickingFolder) {
      WorkFolderPicker(device: app.workDevice)
    }
  }

  /// Picks the computer, keeping the folder only when it is on that computer.
  private func choose(device: String?) {
    app.workDevice = device
    if let folder = app.workFolder, !app.workFolders.folders(on: device).contains(where: { $0.path == folder }) {
      app.workFolder = nil
    }
  }

  private func row(icon: String, title: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .frame(width: 24)
      Text(title)
        .lineLimit(1)
      Image(systemName: "chevron.up.chevron.down")
        .font(.footnote.weight(.medium))
        .foregroundStyle(.tertiary)
    }
    .font(.body)
    .foregroundStyle(.secondary)
    .contentShape(Rectangle())
  }
}
