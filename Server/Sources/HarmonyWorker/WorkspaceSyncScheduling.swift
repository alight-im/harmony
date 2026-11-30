import HarmonyCore
import KwiftDB

/// Schedules a sync atomically with the end of an otherwise idle Work turn.
enum WorkspaceSyncScheduling {
  static func schedule(_ conversation: ConversationRecord, reply: String, at: Int64, rows: HarmonyRows) async throws {
    guard try await WorkspaceSyncEligibility.allows(conversation, rows: rows),
      let device = conversation.device, let folder = conversation.folder
    else { return }
    let call = "workspace-sync-\(reply)"
    let computer = try await rows.find(TunnelDeviceRecord.Key(owner: conversation.owner, device: device))
    guard computer?.isOnline(at: at) == true else {
      let event = ConversationEvent(
        event: call, kind: .workspaceSync, source: device,
        text: "Could not sync the Work folder: its computer is offline.", failed: true, at: at)
      _ = try await ConversationEventDelivery.deliver(event, to: conversation.conversation, owner: conversation.owner, rows: rows)
      return
    }
    try await rows.save(TunnelCallRecord(
      owner: conversation.owner, call: call, device: device, conversation: conversation.conversation,
      input: TunnelCallInput(tool: .syncWorkspace, timeout: 120), folder: folder, created: at, updated: at))
  }
}
