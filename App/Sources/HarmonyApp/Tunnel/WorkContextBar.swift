import HarmonyClient
import HarmonyCore
import SwiftUI

/// The Work controls above a new conversation's composer, on Chat's home
/// page and Work's alike: the computer it works on and its folder.
///
/// Every conversation is made with both (docs/DATA.md, Where a conversation
/// works). Reads the folders from the app's ``AppModel/workFolders`` and
/// keeps the pick in ``AppModel/workDevice`` and ``AppModel/workFolder``;
/// the computer is the server (Cloud) or one of the account's tunnel
/// devices (docs/DATA.md, Tunnel). Untouched, they keep the last pick.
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
        // Cloud is the first choice; the Cloud's own tunnel device is it.
        ForEach(app.tunnelDevices.machines) { device in
          Button {
            choose(device: device.device)
          } label: {
            Label(device.name, systemImage: app.workDevice == device.device ? "checkmark" : "laptopcomputer")
          }
        }
      } label: {
        if let device = app.workDevice.flatMap(app.tunnelDevices.device), !device.isCloud {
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
              systemImage: app.newConversationFolder == folder.path ? "checkmark" : "folder")
          }
        }
        Button {
          isPickingFolder = true
        } label: {
          Label("Add new folder", systemImage: "plus")
        }
      } label: {
        // Chat or Work is the title's choice; here there are only folders.
        row(
          icon: "folder",
          title: app.newConversationFolder.map { ($0 as NSString).lastPathComponent } ?? "Choose folder")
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
