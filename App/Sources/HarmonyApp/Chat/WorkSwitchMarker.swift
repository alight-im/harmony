import Foundation
import HarmonyClient
import HarmonyCore

/// A chat's switch to Work as its transcript shows it: the switch and where
/// the conversation works now (docs/DATA.md, Chats that switch to Work).
struct WorkSwitchMarker: Equatable {
  var upgrade: WorkUpgrade
  /// The folder's name and computer, or "Cloud".
  var place: String

  /// The marker for `conversation`, or nil when it did not switch.
  @MainActor
  static func make(
    for conversation: ConversationRecord?, folders: WorkFoldersModel, devices: TunnelDevicesModel
  ) -> WorkSwitchMarker? {
    guard let conversation, let upgrade = conversation.upgrade else { return nil }
    guard let path = conversation.folder else { return WorkSwitchMarker(upgrade: upgrade, place: "Cloud") }
    let name = (path as NSString).lastPathComponent
    let device = folders.folders.first { $0.path == path }?.device
    let computer = device.flatMap(devices.device)?.name ?? "Cloud"
    return WorkSwitchMarker(upgrade: upgrade, place: "\(name) on \(computer)")
  }
}
