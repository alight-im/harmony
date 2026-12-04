import Foundation
import KwiftDB

/// What saving the account's Cloud computer changes beside its device row
/// (docs/DATA.md, Where a conversation works).
enum CloudComputerPlace {
  /// The folder a Cloud starts with, under the sandbox's persistent `/data`.
  static let defaultFolder = WorkFolderRecord.cloudDefault

  /// Makes `cloud` the account's only Cloud: any other device marked Cloud
  /// (a sandbox deleted and made again) is removed with its calls, and the
  /// logins it held keep naming it, so they serve nothing until someone signs
  /// in again. Gives Cloud a Work folder when it has none, so a new
  /// conversation on Cloud always has one.
  static func settle(_ cloud: TunnelDeviceRecord, rows: HarmonyRows) async throws {
    let owner = cloud.owner
    for other in try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
    where other.isCloud && other.device != cloud.device {
      for call in try await rows.all(TunnelCallRecord.self, where: [.equals("owner", owner), .equals("device", other.device)]) {
        try await rows.remove(call.key)
      }
      try await rows.remove(other.key)
      // A Bot on Cloud stays on Cloud.
      try await BotPlace.move(from: other.device, to: cloud.device, owner: owner, rows: rows)
    }
    let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
    guard !folders.contains(where: { $0.device == nil }) else { return }
    try await rows.save(WorkFolderRecord(
      owner: owner, folder: UUID().uuidString.lowercased(), path: defaultFolder, device: nil))
  }
}
