import HarmonyClient
import HarmonyCore
import SwiftUI

/// Above a chat's composer: Work's computer and folder.
///
/// Reads the folders from the app's ``AppModel/workFolders`` and keeps the pick
/// in ``AppModel/workFolder``; the computer is the server (Cloud) or one of
/// the account's tunnel devices (docs/DATA.md, Tunnel). On the new-chat
/// screen it picks where the new conversation works, or for a chat where it
/// switches to Work. Over an existing chat (`upgrading`) it sits in one
/// compact row, and picking a folder switches that chat to Work there
/// (docs/DATA.md, Chats that switch to Work).
struct WorkContextBar: View {
  /// The existing chat a folder pick switches to Work; nil on the new-chat
  /// screen.
  var upgrading: ConversationModel?
  @Environment(AppModel.self) private var app
  @State private var isPickingFolder = false

  var body: some View {
    Group {
      if upgrading == nil {
        VStack(alignment: .leading, spacing: 22) {
          deviceMenu
          folderMenu
        }
      } else {
        HStack(spacing: 20) {
          deviceMenu
          folderMenu
        }
        .font(.subheadline)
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

  private var deviceMenu: some View {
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
  }

  private var folderMenu: some View {
    Menu {
      ForEach(app.workFolders.folders(on: app.workDevice)) { folder in
        Button {
          choose(folder: folder.path)
        } label: {
          Label(
            (folder.path as NSString).lastPathComponent,
            systemImage: app.workFolder == folder.path && upgrading == nil ? "checkmark" : "folder")
        }
      }
      // Cloud needs no folder to work in.
      if upgrading != nil, app.workDevice == nil {
        Button {
          choose(folder: nil)
        } label: {
          Label("Work on Cloud", systemImage: "cloud")
        }
      }
      Button {
        isPickingFolder = true
      } label: {
        Label("Add new folder", systemImage: "plus")
      }
    } label: {
      if upgrading != nil {
        row(icon: "hammer", title: "Work in…")
      } else {
        // Chat or Work is the title's choice; here there are only folders.
        row(icon: "folder", title: app.workFolder.map { ($0 as NSString).lastPathComponent } ?? "Choose folder")
      }
    }
  }

  /// Picks the computer, keeping the folder only when it is on that computer.
  private func choose(device: String?) {
    app.workDevice = device
    if let folder = app.workFolder, !app.workFolders.folders(on: device).contains(where: { $0.path == folder }) {
      app.workFolder = nil
    }
  }

  /// Picks the folder; over an existing chat, switches it to Work there.
  private func choose(folder: String?) {
    if let folder { app.workFolder = folder }
    guard let upgrading else { return }
    Task { await upgrading.upgradeToWork(folder: folder) }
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
    .font(upgrading == nil ? .body : .subheadline)
    .foregroundStyle(.secondary)
    .contentShape(Rectangle())
  }
}
