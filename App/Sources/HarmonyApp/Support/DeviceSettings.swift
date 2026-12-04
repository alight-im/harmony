import Foundation
import AlightUIOutsiderUI
import SwiftUI

/// Settings that belong to this device, not to the account: appearance,
/// message density, haptics and which Harmony server to dial. Account settings live in
/// `PreferencesModel` and sync across devices.
///
/// Values are kept in `UserDefaults`.
@MainActor
@Observable
final class DeviceSettings {
  private let defaults: UserDefaults

  /// Whether the app follows the system appearance.
  var themeMode: ThemeMode { didSet { defaults.set(themeMode.rawValue, forKey: Key.theme) } }
  /// How tightly messages are laid out.
  var messageDensity: MessageDensity { didSet { defaults.set(messageDensity.rawValue, forKey: Key.density) } }
  /// Whether the app plays haptic taps (``Haptics``).
  var haptics: Bool { didSet { defaults.set(haptics, forKey: Self.hapticsKey) } }
  /// The server host to dial for sync.
  var serverHost: String { didSet { defaults.set(serverHost, forKey: Key.host) } }
  /// The server's UDP port for sync.
  var serverPort: Int { didSet { defaults.set(serverPort, forKey: Key.port) } }
  /// A PEM file of the roots the server's certificate chains to; empty uses the system roots.
  var serverTrustRoots: String { didSet { defaults.set(serverTrustRoots, forKey: Key.trust) } }

  private enum Key {
    static let theme = "settings.theme"
    static let density = "settings.density"
    static let host = "settings.server.host"
    static let port = "settings.server.port"
    static let trust = "settings.server.trust"
  }

  /// Where ``haptics`` is kept; ``Haptics`` reads it directly.
  static let hapticsKey = "settings.haptics"

  /// The public service name. The transport selects its UDP endpoint.
  static let defaultHost = "harmony.alight.im"

  /// Reads the stored settings. Without stored values the server comes from
  /// `HARMONY_SYNC_HOST`, `HARMONY_SYNC_PORT` and `HARMONY_SYNC_TRUST` in the
  /// environment, then falls back to the box on port 4433.
  init(defaults: UserDefaults = .standard, environment: [String: String] = ProcessInfo.processInfo.environment) {
    self.defaults = defaults
    themeMode = defaults.string(forKey: Key.theme).flatMap(ThemeMode.init) ?? .system
    messageDensity = defaults.string(forKey: Key.density).flatMap(MessageDensity.init) ?? .comfortable
    haptics = defaults.object(forKey: Self.hapticsKey) as? Bool ?? true
    let saved = defaults.string(forKey: Key.host)
    let configured = saved ?? environment["HARMONY_SYNC_HOST"] ?? Self.defaultHost
    // Migrate only the retired first-party endpoints. Preserve custom servers.
    switch configured.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "sync.harmony.sunday-cloud.com", "harmony.sunday-cloud.com", "sync.harmony.alight.im":
      serverHost = Self.defaultHost
      if saved != nil { defaults.set(Self.defaultHost, forKey: Key.host) }
    default:
      serverHost = configured
    }
    serverPort =
      defaults.object(forKey: Key.port) as? Int ?? environment["HARMONY_SYNC_PORT"].flatMap(Int.init) ?? 4433
    serverTrustRoots = defaults.string(forKey: Key.trust) ?? environment["HARMONY_SYNC_TRUST"] ?? ""
  }
}
