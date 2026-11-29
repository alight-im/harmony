import Foundation
import HarmonyClient
import HarmonyCore

/// Where a Work folder path is: the computer it is on.
enum WorkFolderPlace {
  /// The tunnel device of the account's Work folder at `path`: the one
  /// `named` names, else the only one the path is on.
  static func device(for path: String, named: TunnelDeviceReference?, on connection: HarmonyConnection) async throws -> String {
    let folders = try await connection.workFolders().synced().filter { $0.path == path }
    if let named {
      let device = try await named.resolve(on: connection)
      guard folders.contains(where: { $0.device == device.device }) else {
        throw WorkFolderFailure.notOnDevice(path, device.name)
      }
      return device.device
    }
    let devices = Set(folders.compactMap(\.device))
    guard let only = devices.first else { throw WorkFolderFailure.noFolder(path) }
    guard devices.count == 1 else { throw WorkFolderFailure.onSeveral(path, devices.sorted()) }
    return only
  }
}

/// A Work folder that cannot be placed on one computer.
enum WorkFolderFailure: Error, CustomStringConvertible {
  case noFolder(String)
  case notOnDevice(String, String)
  case onSeveral(String, [String])

  var description: String {
    switch self {
    case .noFolder(let path): "no Work folder on a computer has the path \(path) (add it in Settings > Work)"
    case .notOnDevice(let path, let device): "\(path) is not a Work folder on \(device)"
    case .onSeveral(let path, let devices): "\(path) is a Work folder on several computers; pass --device (\(devices.joined(separator: ", ")))"
    }
  }
}
