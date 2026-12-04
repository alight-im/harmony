import Foundation
import HarmonyClient

/// Where the app dials its Harmony server.
struct ServerEndpoint: Hashable {
  var host: String
  var port: Int
  /// A PEM file of trusted roots; `nil` uses the platform's roots.
  var trustRoots: String?

  /// Cloudflare serves HTTPS. QUIC on UDP 4433 goes to the direct record.
  var syncHost: String {
    host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "harmony.alight.im"
      ? "sync.harmony.alight.im" : host
  }

  /// The HTTP root that moves attachment bytes (docs/DATA.md, Moving bytes):
  /// a `sync.<domain>` host is served over HTTPS at `https://<domain>`; any
  /// other server answers on its own HTTP port.
  var filesBase: URL { FileTransfer.base(forSyncHost: syncHost) }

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
