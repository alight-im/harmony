import Foundation
import HarmonyCore
import Kten
import KwiftDB
import Testing

/// Pressing a button of a list a script showed (docs/DATA.md, Buttons in lists).
@Suite("Pressing a button in a shown list")
struct ShownActionPressTests {
  private static let at: Int64 = 1_763_000_000_000

  private static func list(
    machine: String = TunnelDeviceRecord.machine(of: "mac"), request: Data? = Data([7])
  ) -> ShownList {
    let action = ShownList.Action(
      name: "Stop", isDestructive: true, app: "aws", operation: "ec2 stop-instances", machine: machine, request: request)
    return ShownList(
      title: "Machines", columns: [ShownList.Column(name: "Name", isBadge: false)],
      rows: [ShownList.Row(cells: [.text("web")], group: nil, details: [], actions: [action])], total: 1)
  }

  /// Presses as `who` in a list of ada's script, which ran on `mac` for
  /// `requester`: the outcome, and the call it queued.
  private func press(
    _ list: ShownList, as who: String = "ada", requester: TunnelCallRequester? = .account, deskSeen: Int64 = at,
    row: Int = 0, call: String = "pressed", folderOnDesk: Bool = false
  ) async throws -> (outcome: String, queued: TunnelCallRecord?) {
    let harness = try await SyncHarness()
    let replica = try await harness.replica(who)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for (device, seen) in [("mac", Self.at), ("desk", deskSeen)] {
        try await rows.save(TunnelDeviceRecord(
          owner: "ada", device: device, name: device, platform: .macOS, keyHash: "h", seen: seen, created: Self.at))
      }
      var input = TunnelCallInput(tool: .runScript, script: "Show(machines)")
      input.requester = requester?.rawValue
      var script = TunnelCallRecord(
        owner: "ada", call: "script", device: "mac", conversation: "chat", input: input, folder: "/work", state: .done,
        created: Self.at, updated: Self.at)
      script.shown = [list]
      try await rows.save(script)
      if folderOnDesk {
        var chat = ConversationRecord(owner: "ada", conversation: "chat", title: "chat", created: Self.at, updated: Self.at)
        chat.folder = "/desk/work"
        try await rows.save(chat)
        try await rows.save(WorkFolderRecord(owner: "ada", folder: "work", path: "/desk/work", device: "desk"))
      }
    }
    let id = try await replica.mutate(
      name: HarmonyMutationName.tunnelShownPress.rawValue,
      arguments: try ValueEncoder().encode(ShownActionPress(
        call: call, source: ShownList.Source(call: "script", list: 0), row: row, action: 0, at: Self.at)))
    let outcome = SyncHarness.outcome(id, in: try await harness.sync(replica))
    let queued = try await harness.server.change { run in
      try await HarmonyRows(run).find(TunnelCallRecord.Key(owner: "ada", call: "pressed"))
    }
    await harness.close()
    return ("\(outcome.map { "\($0)" } ?? "none")", queued)
  }

  @Test("it queues the stored call where the script ran, for whom it ran", .timeLimit(.minutes(1)))
  func queues() async throws {
    let queued = try #require(try await press(Self.list()).queued)
    #expect(queued.input.tool == TunnelTool.hostCall.rawValue)
    #expect(queued.input.request == Data([7]))
    #expect([queued.device, queued.folder, queued.conversation] == ["mac", "/work", "chat"])
    #expect(queued.requester == .account)
    #expect(try await press(Self.list(), requester: .bot).queued?.requester == .bot)
  }

  @Test("a call for another machine runs there, without the script's folder", .timeLimit(.minutes(1)))
  func otherMachine() async throws {
    let desk = TunnelDeviceRecord.machine(of: "desk")
    let queued = try #require(try await press(Self.list(machine: desk)).queued)
    #expect([queued.device, queued.folder] == ["desk", ""])
    #expect(try await press(Self.list(machine: desk), requester: .bot).queued == nil)
    #expect(try await press(Self.list(machine: desk), requester: nil).queued == nil)
    #expect(try await press(Self.list(machine: desk), deskSeen: 0).queued == nil)
  }

  @Test("on another machine it runs in the conversation's Work folder there", .timeLimit(.minutes(1)))
  func otherMachineFolder() async throws {
    let desk = TunnelDeviceRecord.machine(of: "desk")
    let queued = try #require(try await press(Self.list(machine: desk), folderOnDesk: true).queued)
    #expect([queued.device, queued.folder] == ["desk", "/desk/work"])
  }

  @Test("a call id which exists is not written over", .timeLimit(.minutes(1)))
  func existingCall() async throws {
    let refused = try await press(Self.list(), call: "script")
    #expect(refused.outcome.contains("already a call"))
  }

  /// Claims `record` `after` milliseconds after it was queued: what the
  /// computer gets, and the call as it is then.
  private func claim(_ record: TunnelCallRecord, after: Int64) async throws -> (taken: Bool, call: TunnelCallRecord?) {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in try await HarmonyRows(run).save(record) }
    let id = try await replica.mutate(
      name: HarmonyMutationName.tunnelCallClaim.rawValue,
      arguments: try ValueEncoder().encode(TunnelCallClaim(call: record.call, at: record.created + after)))
    let outcome = SyncHarness.outcome(id, in: try await harness.sync(replica))
    let call = try await harness.find(TunnelCallRecord.Key(owner: "ada", call: record.call))
    await harness.close()
    guard case .value(let value)? = outcome else { return (false, call) }
    return (value != .null, call)
  }

  @Test("a pressed call which waited too long is ended, and no other is", .timeLimit(.minutes(1)))
  func lateClaim() async throws {
    let pressed = try #require(try await press(Self.list()).queued)
    #expect(try await claim(pressed, after: TunnelCallInput.longestPressWait).taken)
    let late = try await claim(pressed, after: TunnelCallInput.longestPressWait + 1)
    #expect(!late.taken && late.call?.state == .done)
    struct Answer: Decodable { var error: String? }
    let bytes = try #require(late.call?.output.flatMap { Data(base64Encoded: $0) })
    #expect(try KtenDecoder().decode(Answer.self, from: bytes).error != nil)
    var forwarded = pressed
    forwarded.input.pressed = nil
    #expect(try await claim(forwarded, after: 600_000).taken)
  }

  @Test("the queries of a script's call answer its lists without their calls", .timeLimit(.minutes(1)))
  func queries() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      var script = TunnelCallRecord(
        owner: "ada", call: "script", device: "mac", conversation: "chat",
        input: TunnelCallInput(tool: .runScript, script: "Show(machines)"), folder: "/work", state: .done,
        created: Self.at, updated: Self.at)
      script.shown = [Self.list()]
      try await HarmonyRows(run).save(script)
    }
    let asked: [(HarmonyQueryName, Value)] = [
      (.tunnelCall, try ValueEncoder().encode(TunnelCallTarget(call: "script"))),
      (.tunnelJob, try ValueEncoder().encode(TunnelJobTarget(job: "scr"))),
      (.tunnelJobs, try ValueEncoder().encode(TunnelJobsTarget(conversation: "chat"))),
    ]
    for (name, arguments) in asked {
      let value = try #require(try await harness.subscribe(replica, name, arguments).1)
      let calls = name == .tunnelJobs
        ? try ValueDecoder().decode([TunnelCallRecord].self, from: value)
        : [try ValueDecoder().decode(TunnelCallRecord.self, from: value)]
      let action = try #require(calls.first?.shown?.first?.rows.first?.actions.first)
      #expect(action.name == "Stop" && action.request == nil)
    }
    await harness.close()
  }

  @Test("lists too large lose the buttons of their last rows before any row")
  func fitted() throws {
    var list = Self.list(request: Data(count: 2_000))
    list.rows = Array(repeating: list.rows[0], count: 40)
    list.total = 40
    let fitted = try #require(try ShownList.fitted([list])?.first)
    #expect(fitted.rows.count == 40)
    #expect(fitted.rows.first?.actions.isEmpty == false)
    #expect(fitted.rows.last?.actions.isEmpty == true)
  }

  @Test("another account, a missing row, a list without its calls and a folder listing are refused", .timeLimit(.minutes(1)))
  func refused() async throws {
    #expect(try await press(Self.list(), as: "bob").queued == nil)
    let missing = try await press(Self.list(), row: 3)
    #expect(missing.queued == nil && missing.outcome.contains("no longer kept"))
    #expect(try await press(Self.list(request: nil)).queued == nil)
    let listing = try FolderListing.encode(FolderListing.Request(path: nil))
    #expect(try await press(Self.list(request: listing)).queued == nil)
  }

  @Test("a reply's copy names the button and not its call")
  func withoutRequests() {
    let action = Self.list().withoutRequests.rows[0].actions[0]
    #expect(action.name == "Stop" && action.operation == "ec2 stop-instances" && action.request == nil)
  }
}
