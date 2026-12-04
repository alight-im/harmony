#if os(macOS)
  import CryptoKit
  import Foundation
  import HarmonyClient
  import HarmonyCore
  import HarmonyTunnelConfiguration
  import Logging
  import ServiceManagement

  /// Turns this Mac's tunnel on and off: the device row, the agent's
  /// credentials file and the launch agent (docs/DATA.md, Tunnel).
  ///
  /// Nothing changes before the person approves in Settings > Tunnel.
  @MainActor
  struct TunnelSetup {
    /// The bundled agent's plist in `Contents/Library/LaunchAgents`.
    static let agentPlist = "ai.sunday.harmony.tunnel.plist"

    let connection: HarmonyConnection
    let minter: Minter

    private var service: SMAppService { SMAppService.agent(plistName: Self.agentPlist) }

    /// This Mac's device, when its tunnel is set up.
    static var localDevice: String? {
      // No credentials file is a Mac that is not set up; one that cannot be
      // read is a failure to log.
      guard FileManager.default.fileExists(atPath: TunnelCredentials.file.path(percentEncoded: false)) else {
        return nil
      }
      do {
        return try TunnelCredentials.load().device
      } catch {
        logger.error("could not read the tunnel credentials", metadata: ["error": "\(error)"])
        return nil
      }
    }

    private static let logger = Logger(label: "harmony.tunnel-setup")

    /// Where the launch agent stands.
    var status: SMAppService.Status { service.status }

    /// Sets this Mac up and starts its agent. Answers whether macOS still
    /// needs the person to allow it in System Settings > Login Items, whose
    /// pane it then opens.
    func turnOn(owner: String, endpoint: ServerEndpoint) async throws -> Bool {
      var generator = SystemRandomNumberGenerator()
      let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
      let device = Self.localDevice ?? minter.id()
      try await connection.saveTunnelDevice(TunnelDeviceSave(
        device: device, name: Host.current().localizedName ?? "Mac", platform: .macOS,
        keyHash: Data(SHA256.hash(data: key)).base64URLText, at: minter.now()))
      try TunnelCredentials(
        owner: owner, device: device, key: key.base64URLText, host: endpoint.syncHost, port: endpoint.port,
        trustRoots: endpoint.trustRoots
      ).save()
      // Registering again restarts the agent with the new key.
      if service.status == .enabled { try await service.unregister() }
      do {
        try service.register()
      } catch where service.status == .requiresApproval {
        // macOS refuses until the person allows it; the pane below asks.
        Self.logger.notice("the tunnel agent waits for approval in Login Items", metadata: ["error": "\(error)"])
      }
      guard service.status == .requiresApproval else { return false }
      SMAppService.openSystemSettingsLoginItems()
      return true
    }

    /// Stops the agent and forgets this Mac: the launch agent, the device
    /// with its calls, and the credentials file.
    func turnOff() async throws {
      if service.status != .notRegistered { try await service.unregister() }
      if let device = Self.localDevice {
        try await connection.deleteTunnelDevice(TunnelDeviceTarget(device: device))
      }
      try TunnelCredentials.remove()
    }
  }

  extension Data {
    /// The data as unpadded base64url text.
    fileprivate var base64URLText: String {
      base64EncodedString()
        .replacing("+", with: "-")
        .replacing("/", with: "_")
        .replacing("=", with: "")
    }
  }
#endif
