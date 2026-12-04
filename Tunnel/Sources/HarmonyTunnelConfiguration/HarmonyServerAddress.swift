import Foundation

/// Where Harmony's public server is, for tools that have no setting of their
/// own (the apps keep theirs in Settings).
public enum HarmonyServerAddress {
  /// The public service name.
  public static let standardHost = "harmony.alight.im"
  /// The sync UDP port.
  public static let standardPort = 4433

  /// The host QUIC sync dials for `host`: Cloudflare serves HTTPS on the
  /// public name, and sync goes to its direct `sync.` record. Any other host
  /// is dialed as it is.
  public static func syncHost(for host: String) -> String {
    let name = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return name == standardHost ? "sync." + standardHost : host
  }
}
