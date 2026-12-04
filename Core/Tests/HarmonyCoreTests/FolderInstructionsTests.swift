import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// What a Work folder told a conversation (docs/DATA.md, Folder instructions).
@Suite("Folder instructions")
struct FolderInstructionsTests {
  private static let at: Int64 = 1_763_000_000_000

  private static func row(folder: String = "/work", device: String = "mac") -> FolderInstructionsRecord {
    FolderInstructionsRecord(
      owner: "ada", conversation: "c1", folder: folder, device: device,
      contents: FolderInstructions.Contents(
        instructions: "Use tabs.",
        skills: [FolderInstructions.Skill(name: "ship", description: "Ships", path: "skills/ship/SKILL.md")]),
      read: at)
  }

  private static func harness(row: FolderInstructionsRecord = row()) async throws -> SyncHarness {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(ConversationRecord(
        owner: "ada", conversation: "c1", title: "Chat", kind: .work, folder: "/work", device: "mac",
        created: at, updated: at))
      try await rows.save(TunnelDeviceRecord(
        owner: "ada", device: "mac", name: "Mac", platform: .macOS, keyHash: "h", seen: at, created: at))
      try await rows.save(row)
    }
    return harness
  }

  private static func loaded(_ who: String, in harness: SyncHarness) async throws -> FolderInstructions.Loaded? {
    let replica = try await harness.replica(who)
    let value = try await harness.subscribe(
      replica, .folderInstructions, try ValueEncoder().encode(FolderInstructionsQuery(conversation: "c1"))).1
    return try ValueDecoder().decode(FolderInstructions.Loaded?.self, from: try #require(value))
  }

  @Test("only its owner is told what was loaded", .timeLimit(.minutes(1)))
  func owner() async throws {
    let harness = try await Self.harness()
    let loaded = try await Self.loaded("ada", in: harness)
    #expect(loaded?.hasInstructions == true && loaded?.skills == ["ship"])
    #expect(try await Self.loaded("bob", in: harness) == nil)
    await harness.close()
  }

  @Test("another folder's or computer's reading is not listed", .timeLimit(.minutes(1)))
  func moved() async throws {
    for row in [Self.row(folder: "/other"), Self.row(device: "desk")] {
      let harness = try await Self.harness(row: row)
      #expect(try await Self.loaded("ada", in: harness) == nil)
      await harness.close()
    }
  }

  @Test("it goes with its conversation", .timeLimit(.minutes(1)))
  func deleted() async throws {
    let harness = try await Self.harness()
    let replica = try await harness.replica("ada")
    _ = try await replica.mutate(
      name: HarmonyMutationName.conversationDelete.rawValue,
      arguments: try ValueEncoder().encode(ConversationTarget(conversation: "c1", at: Self.at)))
    _ = try await harness.sync(replica)
    #expect(try await harness.find(FolderInstructionsRecord.Key(owner: "ada", conversation: "c1")) == nil)
    await harness.close()
  }

  @Test("a relay cannot ask for a folder's instructions", .timeLimit(.minutes(1)))
  func relayRefused() async throws {
    let harness = try await Self.harness()
    let replica = try await harness.replica("ada")
    let request = try FolderInstructions.encode(FolderInstructions.Request())
    _ = try await replica.mutate(
      name: HarmonyMutationName.tunnelRelay.rawValue,
      arguments: try ValueEncoder().encode(TunnelRelay(
        call: "relayed", machine: TunnelDeviceRecord.machine(of: "mac"), conversation: "c1", request: request,
        timeout: 30, at: Self.at)))
    _ = try await harness.sync(replica)
    #expect(try await harness.find(TunnelCallRecord.Key(owner: "ada", call: "relayed")) == nil)
    await harness.close()
  }

  @Test("a shown list's button cannot ask for them either", .timeLimit(.minutes(1)))
  func buttonRefused() async throws {
    let harness = try await Self.harness()
    let request = try FolderInstructions.encode(FolderInstructions.Request())
    try await harness.server.change { run in
      var script = TunnelCallRecord(
        owner: "ada", call: "script", device: "mac", conversation: "c1",
        input: TunnelCallInput(tool: .runScript, script: "Show(x)"), folder: "/work", state: .done,
        created: Self.at, updated: Self.at)
      script.shown = [ShownList(
        title: "T", columns: [ShownList.Column(name: "Name", isBadge: false)],
        rows: [ShownList.Row(cells: [.text("x")], group: nil, details: [], actions: [
          ShownList.Action(
            name: "Go", isDestructive: false, app: "a", operation: "b",
            machine: TunnelDeviceRecord.machine(of: "mac"), request: request)
        ])], total: 1)]
      try await HarmonyRows(run).save(script)
    }
    let replica = try await harness.replica("ada")
    _ = try await replica.mutate(
      name: HarmonyMutationName.tunnelShownPress.rawValue,
      arguments: try ValueEncoder().encode(ShownActionPress(
        call: "pressed", source: ShownList.Source(call: "script", list: 0), row: 0, action: 0, at: Self.at)))
    _ = try await harness.sync(replica)
    #expect(try await harness.find(TunnelCallRecord.Key(owner: "ada", call: "pressed")) == nil)
    await harness.close()
  }
}
