import AlightAccountSessions
import Foundation
import HarmonyTunnelConfiguration

/// Who a tunnel signs in as, and where its server is (docs/apps Data,
/// Tunnel).
public enum TunnelIdentity: Sendable {
  /// The Mac app's launch agent: the device key the app wrote in
  /// ``TunnelCredentials``, read again before every session.
  case appDevice(credentialsFile: URL)
  /// A standalone tunnel: its ``TunnelSettings``, signing in with a Harmony
  /// access token for the settings' Alight account from `~/.alight`.
  case alightAccount(TunnelSettings)

  /// The device, server and trust roots to dial.
  func endpoint() throws -> TunnelEndpoint {
    switch self {
    case .appDevice(let file):
      let credentials = try TunnelCredentials.load(from: file)
      return TunnelEndpoint(
        device: credentials.device, host: credentials.host, port: credentials.port,
        trustRoots: credentials.trustRoots)
    case .alightAccount(let settings):
      return TunnelEndpoint(
        device: settings.device, host: settings.host, port: settings.port, trustRoots: settings.trustRoots)
    }
  }

  /// The `hello` credentials, fetched again before every session: the
  /// device's `tunnel:<owner>:<device>:<key>`, or a current Alight access
  /// token for Harmony, which `~/.alight` renews when it expires.
  var signIn: @Sendable () async throws -> String {
    switch self {
    case .appDevice(let file):
      return { try TunnelCredentials.load(from: file).signIn }
    case .alightAccount(let settings):
      let sessions = AlightAccountSessions(client: .harmony)
      let account = settings.account
      return { try await sessions.accessToken(account: account) }
    }
  }

  /// What the log names the sign-in: never a credential.
  var kind: String {
    switch self {
    case .appDevice: "app device"
    case .alightAccount(let settings): "alight account \(settings.account)"
    }
  }
}

/// The device a tunnel serves and the server it dials.
struct TunnelEndpoint: Sendable {
  var device: String
  var host: String
  var port: Int
  var trustRoots: String?
}
