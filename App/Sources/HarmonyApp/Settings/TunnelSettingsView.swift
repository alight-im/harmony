import HarmonyClient
import HarmonyCore
import SwiftUI

#if os(macOS)
  import ServiceManagement
#endif

/// The computers set up to run Work's tools, and, on a Mac, turning this
/// Mac's tunnel on or off (docs/DATA.md, Tunnel).
///
/// Turning it on changes nothing until the person approves what the agent
/// may do; it then starts at login, whether the app is open or not.
struct TunnelSettingsView: View {
  @Environment(AppModel.self) private var app
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings
  @State private var isAsking = false
  @State private var isConfirmingOff = false
  @State private var isWorking = false
  @State private var localDevice: String?
  @State private var needsApproval = false
  @State private var failure: String?

  var body: some View {
    Form {
      #if os(macOS)
        thisMac
      #endif

      Section {
        if app.tunnelDevices.devices.isEmpty {
          Text("No computers yet. Open Harmony on a Mac and turn its tunnel on here.")
            .foregroundStyle(.secondary)
        }
        TimelineView(.periodic(from: .now, by: 10)) { context in
          let now = Int64(context.date.timeIntervalSince1970 * 1000)
          ForEach(app.tunnelDevices.devices) { device in
            TunnelDeviceRow(device: device, isOnline: device.isOnline(at: now), isThisComputer: device.device == localDevice)
          }
        }
      } header: {
        Text("Computers")
      } footer: {
        Text("Work chats in a folder on one of these run their commands and file changes there.")
      }
    }
    .formStyle(.grouped)
    .navigationTitle("Tunnel")
    .task { refreshLocal() }
    .alert("Tunnel", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(failure ?? "")
    }
  }

  #if os(macOS)
    private var setup: TunnelSetup { TunnelSetup(connection: app.connection, minter: app.minter) }

    private var thisMac: some View {
      Section {
        if localDevice == nil {
          Button("Turn On Tunnel…") { isAsking = true }
            .disabled(isWorking)
        } else {
          LabeledContent("Agent", value: needsApproval ? "Waiting for approval in Login Items" : "Starts at login")
          if needsApproval {
            Button("Open Login Items") { SMAppServiceSettings.open() }
          }
          Button("Turn Off Tunnel…", role: .destructive) { isConfirmingOff = true }
            .disabled(isWorking)
        }
      } header: {
        Text("This Mac")
      } footer: {
        Text(
          "The tunnel lets Work chats run shell commands and read, write and delete files on this Mac, as you, in the folders you pick. It runs in the background from login, even when Harmony is closed."
        )
      }
      .confirmationDialog("Let Harmony run Work on this Mac?", isPresented: $isAsking, titleVisibility: .visible) {
        Button("Turn On") { Task { await turnOn() } }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(
          "Work chats will be able to run any shell command and change any file your account can, in the background, starting at login. You can turn it off here at any time. macOS may ask you to allow it in Login Items."
        )
      }
      .confirmationDialog("Turn off the tunnel?", isPresented: $isConfirmingOff, titleVisibility: .visible) {
        Button("Turn Off", role: .destructive) { Task { await turnOff() } }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("The agent stops, and Work chats in this Mac's folders can no longer act here.")
      }
    }

    private func turnOn() async {
      guard let owner = session.userId else { return }
      isWorking = true
      defer { isWorking = false }
      do {
        needsApproval = try await setup.turnOn(owner: owner, endpoint: ServerEndpoint(settings))
      } catch {
        failure = "The tunnel could not be turned on: \(error.localizedDescription)"
      }
      refreshLocal()
    }

    private func turnOff() async {
      isWorking = true
      defer { isWorking = false }
      do {
        try await setup.turnOff()
      } catch {
        failure = "The tunnel could not be turned off: \(error.localizedDescription)"
      }
      needsApproval = false
      refreshLocal()
    }
  #endif

  private func refreshLocal() {
    #if os(macOS)
      localDevice = TunnelSetup.localDevice
      if localDevice != nil { needsApproval = setup.status == .requiresApproval }
    #endif
  }
}
