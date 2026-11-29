import Foundation

/// The sign-in the computer's tunnel agent keeps, read so `harmony` can act
/// for the same account with no flags (docs/CLI.md, Sign-in).
///
/// The Mac app writes the file when the person turns the tunnel on
/// (docs/DATA.md, Tunnel): the owner, the device and its key, and the
/// server's host and port. The server signs `tunnel:<owner>:<device>:<key>`
/// in as the owner, so every query the apps make is open to it. The key is
/// never printed.
struct TunnelSignIn: Decodable, Sendable {
  var owner: String
  var device: String
  var key: String
  var host: String
  var port: Int
  var trustRoots: String?

  /// The `hello` credentials the server accepts for this device.
  var credentials: String { "tunnel:\(owner):\(device):\(key)" }

  /// `~/Library/Application Support/Harmony/tunnel-device.plist` on Darwin,
  /// `$XDG_DATA_HOME/Harmony/tunnel-device.plist` or
  /// `~/.local/share/Harmony/tunnel-device.plist` elsewhere: where the
  /// tunnel agent's `TunnelCredentials` lives.
  static var file: URL {
    #if canImport(Darwin)
      let support = URL.applicationSupportDirectory
    #else
      let environment = ProcessInfo.processInfo.environment
      let support = environment["XDG_DATA_HOME"].map { URL(filePath: $0, directoryHint: .isDirectory) }
        ?? URL.homeDirectory.appending(path: ".local/share", directoryHint: .isDirectory)
    #endif
    return support.appending(path: "Harmony/tunnel-device.plist", directoryHint: .notDirectory)
  }

  /// The stored sign-in, or nil when this computer has no tunnel turned on.
  static func stored(in file: URL = file) throws -> TunnelSignIn? {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
    do {
      return try PropertyListDecoder().decode(TunnelSignIn.self, from: Data(contentsOf: file))
    } catch {
      throw AccountFailure.unreadableTunnelSignIn(file.path(percentEncoded: false), "\(error)")
    }
  }
}
