import Foundation

import Kten

/// The computer new conversations made from this device's `harmony` work on:
/// Cloud until a machine is picked, then the last one picked (docs/DATA.md,
/// Where a conversation works). Kept on this device in `computer.kten` in
/// Harmony's data folder, as the apps keep theirs.
public struct ComputerPick: Codable, Sendable, Equatable {
  /// The picked machine's `tunnel_devices` id; nil for Cloud.
  public var device: String?

  public init(device: String?) {
    self.device = device
  }

  /// `computer.kten` in Harmony's data folder.
  public static var file: URL {
    HarmonySupport.harmony.appending(path: "computer.kten", directoryHint: .notDirectory)
  }

  /// The pick in `file`; Cloud when nothing was ever picked.
  public static func stored(in file: URL = Self.file) throws -> ComputerPick {
    let data: Data
    do {
      data = try Data(contentsOf: file)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
      return ComputerPick(device: nil)
    }
    return try KtenDecoder().decode(ComputerPick.self, from: data)
  }

  /// Keeps the pick in `file`, readable and writable by the person alone.
  public func save(to file: URL = Self.file) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try KtenEncoder().encode(self).write(to: file, options: [.atomic])
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
  }
}
