import Foundation

/// What the Mac app's `harmony-tunnel` launch agent signs in with, kept in a
/// file only the person's account can read (docs/apps Data, Tunnel).
///
/// The Mac app writes it when the person turns the tunnel on and deletes it
/// when they turn it off; the agent reads it again before every session. A
/// standalone tunnel has none: it signs in with the computer's Alight Account
/// (``TunnelSettings``).
public struct TunnelCredentials: Codable, Sendable, Equatable {
  public var owner: String
  public var device: String
  /// The device's key as base64url; the server holds only its hash.
  public var key: String
  public var host: String
  public var port: Int
  /// A PEM file of trusted roots; nil uses the system's.
  public var trustRoots: String?

  public init(owner: String, device: String, key: String, host: String, port: Int, trustRoots: String? = nil) {
    self.owner = owner
    self.device = device
    self.key = key
    self.host = host
    self.port = port
    self.trustRoots = trustRoots
  }

  /// The `hello` credentials: `tunnel:<owner>:<device>:<key>`.
  public var signIn: String { "tunnel:\(owner):\(device):\(key)" }

  /// `tunnel-device.plist` in ``HarmonySupport/harmony``.
  public static var file: URL {
    HarmonySupport.harmony.appending(path: "tunnel-device.plist", directoryHint: .notDirectory)
  }

  /// The credentials in `file`, or nil when there is no such file (this
  /// computer's app has no tunnel turned on).
  public static func stored(in file: URL = Self.file) throws -> TunnelCredentials? {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
    return try load(from: file)
  }

  /// Reads the credentials in `file`.
  public static func load(from file: URL = Self.file) throws -> TunnelCredentials {
    try PropertyListDecoder().decode(TunnelCredentials.self, from: Data(contentsOf: file))
  }

  /// Writes the credentials to `file`, readable and writable by the person's
  /// account alone.
  public func save(to file: URL = Self.file) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    try encoder.encode(self).write(to: file, options: [.atomic])
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
  }

  /// Deletes the credentials file, if there is one.
  public static func remove(at file: URL = Self.file) throws {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
    try FileManager.default.removeItem(at: file)
  }
}
