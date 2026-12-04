import Foundation
import Kten

/// What a standalone tunnel, one `harmony tunnel install` set up without the
/// Mac app, needs to reach the server (docs/apps Data, Tunnel): its device,
/// the server, and which Alight Account in `~/.alight` it signs in as.
///
/// It holds no secret. The tunnel asks `~/.alight` for a fresh Harmony
/// access token before every session, so signing that account out of the
/// computer signs the tunnel out too.
public struct TunnelSettings: Codable, Sendable, Equatable {
  /// The `tunnel_devices` id this computer serves.
  public var device: String
  /// The Alight account id, as `~/.alight/accounts.kten` lists it.
  public var account: String
  /// The server's sync host and UDP port.
  public var host: String
  public var port: Int
  /// A PEM file of trusted roots; nil uses the system's.
  public var trustRoots: String?

  public init(device: String, account: String, host: String, port: Int, trustRoots: String? = nil) {
    self.device = device
    self.account = account
    self.host = host
    self.port = port
    self.trustRoots = trustRoots
  }

  /// `tunnel.kten` in ``HarmonySupport/harmony``.
  public static var file: URL {
    HarmonySupport.harmony.appending(path: "tunnel.kten", directoryHint: .notDirectory)
  }

  /// The settings in `file`, or nil when there is no such file (no
  /// standalone tunnel is installed).
  public static func stored(in file: URL = Self.file) throws -> TunnelSettings? {
    let data: Data
    do {
      data = try Data(contentsOf: file)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
      return nil
    }
    return try KtenDecoder().decode(TunnelSettings.self, from: data)
  }

  /// Writes the settings to `file`, readable and writable by the person's
  /// account alone.
  public func save(to file: URL = Self.file) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try KtenEncoder().encode(self).write(to: file, options: [.atomic])
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
  }

  /// Deletes the settings file, if there is one.
  public static func remove(at file: URL = Self.file) throws {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
    try FileManager.default.removeItem(at: file)
  }
}
