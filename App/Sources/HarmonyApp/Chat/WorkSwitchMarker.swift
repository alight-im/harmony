import Foundation
import HarmonyClient
import HarmonyCore

/// A chat's switch to Work as its transcript shows it: the switch and where
/// the conversation works (docs/DATA.md, Where a conversation works).
struct WorkSwitchMarker: Equatable {
  var upgrade: WorkUpgrade
  /// The folder's name and computer, such as "harmony on Mac mini".
  var place: String

  /// The marker for `conversation`, or nil when it did not switch.
  @MainActor
  static func make(for conversation: ConversationRecord?, devices: TunnelDevicesModel) -> WorkSwitchMarker? {
    guard let conversation, let upgrade = conversation.upgrade else { return nil }
    let computer = conversation.device.flatMap(devices.device)?.name ?? "Cloud"
    guard let path = conversation.folder else { return WorkSwitchMarker(upgrade: upgrade, place: computer) }
    return WorkSwitchMarker(upgrade: upgrade, place: "\((path as NSString).lastPathComponent) on \(computer)")
  }
}
