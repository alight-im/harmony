import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// The tunnel's devices and calls (docs/DATA.md, Tunnel).
@Suite("Tunnel data")
struct TunnelDataTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("a device's query leaves out its key hash and seen marks it online", .timeLimit(.minutes(1)))
  func devices() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let (query, _) = try await harness.subscribe(replica, .tunnelDevices)
    let save = try await replica.mutate(name: HarmonyMutationName.tunnelDeviceSave.rawValue, arguments: try ValueEncoder().encode(
      TunnelDeviceSave(device: "mac", name: "Ada's Mac", platform: .macOS, keyHash: "hash", at: Self.at)))
    let seen = try await replica.mutate(name: HarmonyMutationName.tunnelSeen.rawValue, arguments: try ValueEncoder().encode(
      TunnelSeen(device: "mac", at: Self.at + 5)))
    let events = try await harness.sync(replica)

    guard case .value? = SyncHarness.outcome(save, in: events), case .value? = SyncHarness.outcome(seen, in: events) else {
      Issue.record("device writes refused")
      return
    }
    let answer = try #require(SyncHarness.latest(query, in: events))
    guard case .list(let rows) = answer, case .document(let row)? = rows.first else {
      Issue.record("no device listed")
      return
    }
    #expect(row["keyHash"] == nil)
    let devices = try ValueDecoder().decode([TunnelDevice].self, from: answer)
    #expect(devices.map(\.name) == ["Ada's Mac"])
    #expect(devices.first?.isOnline(at: Self.at + 30_000) == true)
    #expect(devices.first?.isOnline(at: Self.at + 90_000) == false)
    await harness.close()
  }

  @Test("a call is claimed once, answered once, and leaves the device's list when done", .timeLimit(.minutes(1)))
  func calls() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(TunnelDeviceRecord(owner: "ada", device: "mac", name: "Mac", platform: .macOS, keyHash: "h", created: Self.at))
      try await rows.save(TunnelCallRecord(
        owner: "ada", call: "c1", device: "mac", conversation: "w", input: TunnelCallInput(tool: .runScript, script: "print(1 + 1)"),
        folder: "~/p", created: Self.at, updated: Self.at))
    }
    let (query, first) = try await harness.subscribe(replica, .tunnelCalls, try ValueEncoder().encode(TunnelDeviceTarget(device: "mac")))
    #expect(try ValueDecoder().decode([TunnelCallRecord].self, from: try #require(first)).map(\.call) == ["c1"])

    let claim = try await replica.mutate(name: HarmonyMutationName.tunnelCallClaim.rawValue, arguments: try ValueEncoder().encode(
      TunnelCallClaim(call: "c1", at: Self.at + 1)))
    let again = try await replica.mutate(name: HarmonyMutationName.tunnelCallClaim.rawValue, arguments: try ValueEncoder().encode(
      TunnelCallClaim(call: "c1", at: Self.at + 2)))
    let finish = try await replica.mutate(name: HarmonyMutationName.tunnelCallFinish.rawValue, arguments: try ValueEncoder().encode(
      TunnelCallFinish(call: "c1", output: "exit status 0\nfile", at: Self.at + 3)))
    let events = try await harness.sync(replica)

    guard case .value(let claimed)? = SyncHarness.outcome(claim, in: events) else {
      Issue.record("claim refused")
      return
    }
    #expect(try ValueDecoder().decode(TunnelCallRecord.self, from: claimed).state == .running)
    #expect(SyncHarness.outcome(again, in: events) == .value(.null))
    #expect(SyncHarness.outcome(finish, in: events) == .value(.bool(true)))
    let listed = try ValueDecoder().decode([TunnelCallRecord].self, from: try #require(SyncHarness.latest(query, in: events)))
    #expect(listed.isEmpty)
    let stored = try await harness.server.change { run in
      try await HarmonyRows(run).find(TunnelCallRecord.Key(owner: "ada", call: "c1"))
    }
    #expect(stored?.state == .done)
    #expect(stored?.output == "exit status 0\nfile")
    await harness.close()
  }

  @Test("a retried monitor batch is not delivered twice after it was read", .timeLimit(.minutes(1)))
  func monitorProgressRetries() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(ConversationRecord(
        owner: "ada", conversation: "w", title: "Work", kind: .work,
        runState: .running, created: Self.at, updated: Self.at))
      try await rows.save(TunnelCallRecord(
        owner: "ada", call: "monitor", device: "mac", conversation: "w",
        input: TunnelCallInput(tool: .runMonitorScript, script: "print(1)"),
        folder: "", state: .running, created: Self.at, updated: Self.at))
    }
    let batch = TunnelCallProgress(call: "monitor", output: "one", at: Self.at + 1, lines: ["one"], sequence: 0)
    let first = try await replica.mutate(
      name: HarmonyMutationName.tunnelCallProgress.rawValue, arguments: try ValueEncoder().encode(batch))
    #expect(SyncHarness.outcome(first, in: try await harness.sync(replica)) == .value(.bool(true)))

    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      let key = ConversationRecord.Key(owner: "ada", conversation: "w")
      var conversation = try #require(try await rows.find(key))
      #expect(conversation.events?.count == 1)
      conversation.events = nil
      try await rows.save(conversation)
    }
    let retry = try await replica.mutate(
      name: HarmonyMutationName.tunnelCallProgress.rawValue, arguments: try ValueEncoder().encode(batch))
    let next = try await replica.mutate(
      name: HarmonyMutationName.tunnelCallProgress.rawValue,
      arguments: try ValueEncoder().encode(
        TunnelCallProgress(call: "monitor", output: "one\ntwo", at: Self.at + 2, lines: ["two"], sequence: 1)))
    let outcomes = try await harness.sync(replica)
    #expect(SyncHarness.outcome(retry, in: outcomes) == .value(.bool(true)))
    #expect(SyncHarness.outcome(next, in: outcomes) == .value(.bool(true)))
    let conversation = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: "w"))
    }
    #expect(conversation?.events?.count == 1)
    #expect(conversation?.events?.first?.text.contains("two") == true)
    await harness.close()
  }

  @Test("a call that can no longer be read is removed, one whose tool is gone is kept, and the list works", .timeLimit(.minutes(1)))
  func unreadableCalls() async throws {
    let harness = try await SyncHarness()
    let removed = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(TunnelCallRecord(
        owner: "ada", call: "c1", device: "mac", conversation: "w", input: TunnelCallInput(tool: .runScript, script: "print(1)"),
        folder: "~/p", created: Self.at, updated: Self.at))
      let table = try #require(try await run.tables().table(named: HarmonyTable.tunnelCalls.name))
      try await run.tables().replace(try Document(encoding: LegacyCall(call: "c0", state: "paused", at: Self.at)), in: table)
      try await run.tables().replace(try Document(encoding: LegacyCall(call: "c2", state: "running", at: Self.at)), in: table)
      return try await rows.removeUnreadable(TunnelCallRecord.self)
    }
    #expect(removed == 1)
    let left = try await harness.server.change { run in
      try await HarmonyRows(run).all(TunnelCallRecord.self, where: [.equals("owner", "ada")]).map(\.call)
    }
    #expect(left == ["c1", "c2"])
    await harness.close()
  }

  /// A call as another version wrote it. Its tool, `command`, is no
  /// `TunnelTool` any more, which stays readable; a state that is no
  /// `TunnelCallState` does not.
  private struct LegacyCall: Encodable {
    struct Input: Encodable { var tool = "command" }
    var owner = "ada", call: String, device = "mac", conversation = "w", input = Input(), folder = "~/p", state: String
    var created: Int64, updated: Int64
    init(call: String, state: String, at: Int64) {
      self.call = call
      self.state = state
      created = at
      updated = at
    }
  }

  @Test("output past the limit keeps its start and its end")
  func clipping() {
    let long = "START" + String(repeating: "a", count: 3 * TunnelCallRecord.outputLimit) + "END"
    let clipped = TunnelCallRecord.clipped(long)
    #expect(clipped.hasSuffix("END"))
    #expect(clipped.hasPrefix("START"))
    #expect(clipped.contains("\(long.count - TunnelCallRecord.outputLimit) characters cut"))
    // The kept text, and one line that says what is missing.
    #expect(clipped.count < TunnelCallRecord.outputLimit + 100)
    #expect(TunnelCallInput(tool: .runScript, timeout: 99_999).allowedSeconds == TunnelCallInput.longestTimeout)
    #expect(TunnelCallInput(tool: .patchAndRunScript, patches: []).allowedSeconds == TunnelCallInput.defaultTimeout)
  }
}
