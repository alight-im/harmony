import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

@Suite("Workspace sync")
struct WorkspaceSyncTests {
  static func started() async throws -> (WorkerRig, ReplyStart) {
    let (rig, command) = try await ReplyIdempotencyTests.queued()
    try await rig.harness.server.change { run in
      let rows = HarmonyRows(run)
      let key = ConversationRecord.Key(owner: Chat.owner, conversation: "c1")
      var conversation = try #require(try await rows.find(key))
      conversation.kind = .work
      conversation.folder = "example/project"
      conversation.device = "mac"
      try await rows.save(conversation)
      try await rows.save(PreferencesRecord(owner: Chat.owner, updated: 100, autoSyncWorkspaces: true))
      try await rows.save(WorkFolderRecord(owner: Chat.owner, folder: "folder", path: "example/project", device: "mac"))
      try await rows.save(TunnelDeviceRecord(
        owner: Chat.owner, device: "mac", name: "Mac", platform: .macOS, keyHash: "h", seen: 100, created: 100))
    }
    let start = try #require(try await ReplySteps.claim(command, reply: "r1", instance: "a", at: 101, on: rig.harness.server))
    return (rig, start)
  }

  @Test("a sync is queued once and cancelled if new work arrives before claim")
  func newWorkBeforeClaim() async throws {
    let (rig, start) = try await Self.started()
    try await ReplySteps.finish(start, as: .completed(text: "Done", usage: nil, model: nil, charge: nil), at: 102, on: rig.harness.server)
    let key = TunnelCallRecord.Key(owner: Chat.owner, call: "workspace-sync-r1")
    let queued = try #require(try await rig.harness.find(key))
    #expect(queued.state == .queued)
    #expect(queued.input.tool == TunnelTool.syncWorkspace.rawValue)

    try await rig.harness.server.change { run in
      let rows = HarmonyRows(run)
      var conversation = try #require(try await rows.find(start.conversationKey))
      conversation.runState = .queued
      try await rows.save(conversation)
    }
    let replica = try await rig.harness.replica(Chat.owner)
    _ = try await replica.mutate(
      name: HarmonyMutationName.tunnelCallClaim.rawValue,
      arguments: try ValueEncoder().encode(TunnelCallClaim(call: key.call, at: 103)))
    try await rig.harness.sync(replica)
    #expect(try await rig.harness.find(key)?.state == .cancelled)
    await rig.harness.close()
  }

  @Test("a running job or sub-agent prevents sync after a reply")
  func activeWorkPreventsSync() async throws {
    let (rig, start) = try await Self.started()
    try await rig.harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(TunnelCallRecord(
        owner: Chat.owner, call: "job", device: "mac", conversation: "c1",
        input: TunnelCallInput(tool: .runScript, script: "print(1)"), folder: "example/project",
        state: .running, created: 101, updated: 101))
      var agent = ConversationRecord(
        owner: Chat.owner, conversation: "child", title: "Child", kind: .work,
        runState: .running, created: 101, updated: 101)
      agent.parent = "c1"
      try await rows.save(agent)
    }
    try await ReplySteps.finish(start, as: .completed(text: "Done", usage: nil, model: nil, charge: nil), at: 102, on: rig.harness.server)
    #expect(try await rig.harness.find(TunnelCallRecord.Key(owner: Chat.owner, call: "workspace-sync-r1")) == nil)
    await rig.harness.close()
  }
}
