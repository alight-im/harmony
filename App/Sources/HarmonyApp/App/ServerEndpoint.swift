import Foundation
import HarmonyClient

/// Where the app dials its Harmony server.
struct ServerEndpoint: Hashable {
  var host: String
  var port: Int
  /// A PEM file of trusted roots; `nil` uses the platform's roots.
  var trustRoots: String?

  /// The HTTP root that moves attachment bytes (docs/DATA.md, Moving bytes):
  /// the box's sync host is served as `harmony.sunday-cloud.com` through its
  /// tunnel; any other server answers on its own HTTP port.
  var filesBase: URL { FileTransfer.base(forSyncHost: host) }

  /// Whether the host and port can be dialed.
  var isValid: Bool { !host.isEmpty && (1...65535).contains(port) }
}

extension ServerEndpoint {
  /// The endpoint the device settings name.
  @MainActor
  init(_ settings: DeviceSettings) {
    self.init(
      host: settings.serverHost.trimmingCharacters(in: .whitespaces),
      port: settings.serverPort,
      trustRoots: settings.serverTrustRoots.isEmpty ? nil : settings.serverTrustRoots
    )
  }
}
