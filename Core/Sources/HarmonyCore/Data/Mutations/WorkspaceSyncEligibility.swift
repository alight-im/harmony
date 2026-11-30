import KwiftDB

/// Checks whether a Work conversation is idle enough to sync its folder.
/// The caller checks and schedules or claims the call in the same transaction.
public enum WorkspaceSyncEligibility {
  /// Whether automatic sync is enabled and no work is queued or running.
  public static func allows(
    _ conversation: ConversationRecord, rows: HarmonyRows, excludingCall: String? = nil
  ) async throws -> Bool {
    guard conversation.kind == .work, conversation.parent == nil, conversation.runState == .idle,
      let folder = conversation.folder, let device = conversation.device,
      conversation.steering?.isEmpty != false,
      !(conversation.events ?? []).contains(where: { $0.kind == .message })
    else { return false }
    let owner = conversation.owner
    guard try await rows.find(PreferencesRecord.Key(owner: owner))?.autoSyncWorkspaces == true else { return false }
    let folders = try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
    guard folders.contains(where: { $0.path == folder && $0.device == device }) else { return false }
    let commands = try await rows.all(CommandRecord.self, where: [
      .equals("owner", owner), .equals("conversation", conversation.conversation),
    ])
    guard !commands.contains(where: { $0.kind == .reply && ($0.state == .queued || $0.state == .running) }) else {
      return false
    }
    let calls = try await rows.all(TunnelCallRecord.self, where: [
      .equals("owner", owner), .equals("conversation", conversation.conversation),
    ])
    guard !calls.contains(where: { $0.call != excludingCall && ($0.state == .queued || $0.state == .running) }) else {
      return false
    }
    let agents = try await rows.all(ConversationRecord.self, where: [
      .equals("owner", owner), .equals("parent", conversation.conversation),
    ])
    return !agents.contains { $0.runState != .idle }
  }
}
