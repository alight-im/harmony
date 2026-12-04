import Foundation
import HarmonyCore
import Kten
import KwiftDB
import Testing

/// The tunnel's devices and calls (docs/DATA.md, Tunnel).
@Suite("Tunnel data")
struct TunnelDataTests {
  static let at: Int64 = 1_763_000_000_000
  static let list = ShownList(
    title: "Files", columns: [.init(name: "Name", isBadge: false)],
    rows: [.init(cells: [.text("file")], group: nil, details: [])], total: 1)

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

  @Test("renaming changes only the caller's computer and refuses an empty name", .timeLimit(.minutes(1)))
  func rename() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      for owner in ["ada", "bob"] {
        try await HarmonyRows(run).save(TunnelDeviceRecord(
          owner: owner, device: "mac", name: "Mac", platform: .macOS, keyHash: "h", seen: Self.at, created: Self.at))
      }
    }
    func rename(_ device: String, _ name: String) async throws -> KwiftDB.Value? {
      let id = try await replica.mutate(
        name: HarmonyMutationName.tunnelDeviceRename.rawValue,
        arguments: try ValueEncoder().encode(TunnelDeviceRename(device: device, name: name)))
      guard case .value(let value)? = SyncHarness.outcome(id, in: try await harness.sync(replica)) else { return nil }
      return value
    }
    #expect(try await rename("mac", "  Desk  ") != nil)
    #expect(try await rename("mac", "  ") == nil)
    #expect(try await rename("gone", "Desk") == nil)
    let stored = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      return [
        try await rows.find(TunnelDeviceRecord.Key(owner: "ada", device: "mac")),
        try await rows.find(TunnelDeviceRecord.Key(owner: "bob", device: "mac")),
      ]
    }
    #expect(stored.map { $0?.name } == ["Desk", "Mac"])
    #expect(stored.first??.keyHash == "h")
    #expect(stored.first??.seen == Self.at)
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
      TunnelCallFinish(call: "c1", output: "exit status 0\nfile", shown: [Self.list], at: Self.at + 3)))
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
    var list = Self.list
    list.source = ShownList.Source(call: "c1", list: 0)
    #expect(stored?.shown == [list])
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

  @Test("a list too big to store keeps its title and its count, and loses rows")
  func shownLists() throws {
    let row = ShownList.Row(cells: [.text(String(repeating: "a", count: 400)), .integer(1)], group: nil, details: [])
    let columns = [ShownList.Column(name: "Name", isBadge: false), ShownList.Column(name: "Count", isBadge: false)]
    let big = ShownList(title: "Big", columns: columns, rows: Array(repeating: row, count: 200), total: 200)
    let small = ShownList(title: "Small", columns: columns, rows: [row], total: 1)
    let fitted = try #require(try ShownList.fitted([big, small]))
    #expect(try KtenEncoder().encode(fitted).count <= ShownList.mostBytes)
    #expect(fitted[0].title == "Big" && fitted[0].total == 200)
    #expect(!fitted[0].rows.isEmpty && fitted[0].rows.count < 200)
    #expect(fitted[1] == small)
    #expect(try ShownList.fitted([]) == nil)
  }

  /// ``ShownList`` as it was stored before it had a look or `inChat`.
  private struct EarlierList: Codable {
    var title: String?
    var columns: [ShownList.Column]
    var rows: [ShownList.Row]
    var total: Int
  }

  @Test("a list stored before looks and .inChat() still reads, and stays in the chat")
  func earlierLists() throws {
    let earlier = EarlierList(
      title: "Old", columns: [.init(name: "Name", isBadge: false)],
      rows: [.init(cells: [.text("web")], group: nil, details: [])], total: 1)
    let read = try KtenDecoder().decode(ShownList.self, from: KtenEncoder().encode(earlier))
    #expect(read.title == "Old" && read.rows == earlier.rows)
    #expect(read.look == nil && read.inChat == nil)
    #expect(read.appearsInChat)
  }

  @Test("a log too big to store keeps its end")
  func shownLogs() throws {
    let rows = (0..<200).map {
      ShownList.Row(cells: [.text(String(repeating: "a", count: 400) + " \($0)")], group: nil, details: [])
    }
    let log = ShownList(
      title: nil, columns: [.init(name: "Output", isBadge: false)], rows: rows, total: 200,
      look: .log(exitCode: 1), inChat: false)
    let fitted = try #require(try ShownList.fitted([log])?.first)
    #expect(fitted.rows.count < 200)
    #expect(fitted.rows.last == rows.last)
    #expect(fitted.look == log.look && fitted.total == 200 && !fitted.appearsInChat)
  }

  @Test("a launched skill follows the output whole, however long")
  func launchedSkill() {
    let text = "START" + String(repeating: "s", count: 4 * TunnelCallRecord.outputLimit) + "END"
    let answer = LaunchedSkill.answer(
      "Launched.", launching: [LaunchedSkill(name: "swift", path: "skills/swift/SKILL.md", text: text)])
    #expect(answer == "Launched.\n\nThe skill swift (skills/swift/SKILL.md), whole:\n\n" + text)
    #expect(LaunchedSkill.answer("Out", launching: []) == "Out")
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
    #expect(TunnelCallRecord.clipped(String(long.suffix(TunnelCallRecord.outputLimit))).count == TunnelCallRecord.outputLimit)
    #expect(TunnelCallInput(tool: .runScript, timeout: 99_999).allowedSeconds == TunnelCallInput.longestTimeout)
    #expect(TunnelCallInput(tool: .patchAndRunScript, patches: []).allowedSeconds == TunnelCallInput.defaultTimeout)
  }
}
