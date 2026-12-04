import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// Where the Chat Bot runs: choosing it, losing it and keeping to it
/// (docs/DATA.md, Bots).
@Suite("Bot computer")
struct BotComputerTests {
  static let at: Int64 = 1_763_000_000_000

  private static func start() async throws -> (SyncHarness, Replica) {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(AccountRecord(owner: "ada", tier: "pro", created: 1))
      try await rows.save(device("mac", "Mac"))
      try await rows.save(device("studio", "Studio"))
      try await rows.save(BotRecord(
        owner: "ada", bot: BotRecord.chatID, kind: .chat, name: "Dot", instructions: "", created: 1, updated: 1))
      try await rows.save(ConversationRecord(
        owner: "ada", conversation: BotRecord.conversationID(for: "t1"), title: "Tidy", kind: .work, created: 1, updated: 1))
      var sub = ConversationRecord(
        owner: "ada", conversation: "sub", title: "Sub", kind: .work, created: 1, updated: 1)
      sub.parent = BotRecord.conversationID(for: "t1")
      try await rows.save(sub)
    }
    return (harness, try await harness.replica("ada"))
  }

  private static func device(_ id: String, _ name: String) -> TunnelDeviceRecord {
    TunnelDeviceRecord(owner: "ada", device: id, name: name, platform: .macOS, keyHash: "key-\(id)", created: at, limitsBots: true)
  }

  private static func mutate<Arguments: Encodable>(
    _ name: HarmonyMutationName, _ arguments: Arguments, on harness: SyncHarness, _ replica: Replica
  ) async throws {
    _ = try await replica.mutate(name: name.rawValue, arguments: try ValueEncoder().encode(arguments))
    try await harness.sync(replica)
  }

  private static func chosen(_ harness: SyncHarness) async throws -> String? {
    try await harness.server.change { run in
      try await HarmonyRows(run).find(BotRecord.Key(owner: "ada", bot: BotRecord.chatID))?.computer
    }
  }

  @Test("the choice is kept through other edits, and a removed computer leaves none", .timeLimit(.minutes(1)))
  func chooseAndRemove() async throws {
    let (harness, replica) = try await Self.start()
    #expect(try await Self.chosen(harness) == nil)
    try await Self.mutate(.botComputer, BotComputerSave(computer: "studio", at: Self.at), on: harness, replica)
    #expect(try await Self.chosen(harness) == "studio")
    try await Self.mutate(
      .botEdit, BotEdit(BotRecord.chatID, name: "Ada", instructions: nil, enabled: nil, at: Self.at + 1),
      on: harness, replica)
    #expect(try await Self.chosen(harness) == "studio")
    // Someone else's, or no, computer is not chosen.
    try await Self.mutate(.botComputer, BotComputerSave(computer: "other", at: Self.at + 2), on: harness, replica)
    #expect(try await Self.chosen(harness) == "studio")
    try await Self.mutate(.tunnelDeviceDelete, TunnelDeviceTarget(device: "mac"), on: harness, replica)
    #expect(try await Self.chosen(harness) == "studio")
    try await Self.mutate(.tunnelDeviceDelete, TunnelDeviceTarget(device: "studio"), on: harness, replica)
    #expect(try await Self.chosen(harness) == nil)
    await harness.close()
  }

  @Test(
    "a Bot's scripts, its tasks' and their sub-agents' reach no other machine", .timeLimit(.minutes(1)),
    arguments: [BotRecord.chatConversationID, BotRecord.conversationID(for: "t1"), "sub"])
  func noOtherMachine(conversation: String) async throws {
    let (harness, replica) = try await Self.start()
    let machine = TunnelDeviceRecord.machine(of: "mac")
    try await Self.mutate(
      .tunnelRelay, TunnelRelay(
        call: "r1", machine: machine, conversation: conversation, request: Data(), timeout: nil, at: Self.at),
      on: harness, replica)
    // Nor when the script names no conversation: the call it runs in does.
    try await harness.server.change { run in
      try await HarmonyRows(run).save(TunnelCallRecord(
        owner: "ada", call: "s", device: "studio", conversation: conversation,
        input: TunnelCallInput(tool: .runScript), folder: BotRecord.folder, state: .running, created: Self.at,
        updated: Self.at))
    }
    try await Self.mutate(
      .tunnelRelay, TunnelRelay(
        call: "r2", machine: machine, conversation: nil, request: Data(), timeout: nil, at: Self.at, source: "s"),
      on: harness, replica)
    let calls = try await harness.server.change { run in try await HarmonyRows(run).all(TunnelCallRecord.self) }
    #expect(calls.map(\.call) == ["s"])
    await harness.close()
  }

  @Test("a chain with a parent which is gone counts as the Bot's")
  func lostParent() async throws {
    let harness = try await SyncHarness()
    let found = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for (id, parent) in [("orphan", "gone"), ("under-orphan", "orphan"), ("chat", nil), ("child", "chat")]
        as [(String, String?)]
      {
        var record = ConversationRecord(owner: "ada", conversation: id, title: id, created: 1, updated: 1)
        record.parent = parent
        try await rows.save(record)
      }
      var found: [Bool] = []
      for id in ["orphan", "under-orphan", "chat", "child", "never-made", ""] {
        found.append(try await BotPlace.isBots(id, owner: "ada", rows: rows))
      }
      return found
    }
    #expect(found == [true, true, false, false, false, false])
    await harness.close()
  }

  @Test("the Bot's threads are made with no folder, computer or bash mode", .timeLimit(.minutes(1)))
  func threads() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      try await HarmonyRows(run).save(AccountRecord(owner: "ada", tier: "pro", created: 1))
    }
    for (bot, kind) in [(BotRecord.chatID, BotRecord.Kind.chat), ("t1", .agent)] {
      try await Self.mutate(
        .botSave, BotSave(bot: bot, kind: kind, name: "Dot", instructions: "Tidy.", enabled: true, at: Self.at),
        on: harness, replica)
    }
    let threads = try await harness.server.change { run in
      try await HarmonyRows(run).all(ConversationRecord.self)
    }
    #expect(threads.map(\.kind).contains(.work) && threads.count == 2)
    #expect(threads.allSatisfy { $0.folder == nil && $0.device == nil && $0.bashMode == nil })
    await harness.close()
  }

  @Test("a sub-agent under the Bot is given no mount", .timeLimit(.minutes(1)))
  func noMount() async throws {
    let (harness, replica) = try await Self.start()
    let thread = BotRecord.conversationID(for: "t1")
    // Even where the thread was somehow given a folder.
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      var mac = Self.device("mac", "Mac")
      mac.mounts = true
      try await rows.save(mac)
      try await rows.save(WorkFolderRecord(owner: "ada", folder: "w", path: "/work", device: "mac"))
      try await rows.save(ConversationRecord(
        owner: "ada", conversation: thread, title: "Tidy", kind: .work, folder: "/work", device: "mac", created: 1,
        updated: 1))
    }
    try await Self.mutate(
      .send, SendMessage(
        command: "k", conversation: "child",
        newConversation: NewConversation(title: "Child", kind: .work, parent: thread, place: .mount),
        message: "m", parent: nil, text: "go", at: Self.at), on: harness, replica)
    let child = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: "child"))
    }
    #expect(child?.parent == thread && child?.mount == nil)
    await harness.close()
  }

  @Test("folders are listed by their own function, never by a forwarded call", .timeLimit(.minutes(1)))
  func folderListing() async throws {
    let (harness, replica) = try await Self.start()
    try await harness.server.change { run in
      var mac = Self.device("mac", "Mac")
      mac.seen = Self.at
      try await HarmonyRows(run).save(mac)
    }
    try await Self.mutate(
      .tunnelRelay, TunnelRelay(
        call: "relayed", machine: TunnelDeviceRecord.machine(of: "mac"), conversation: nil,
        request: try FolderListing.encode(FolderListing.Request(path: nil)), timeout: nil, at: Self.at),
      on: harness, replica)
    try await Self.mutate(
      .tunnelFolders, TunnelFolderList(call: "listed", device: "mac", path: "/work", at: Self.at), on: harness, replica)
    let calls = try await harness.server.change { run in try await HarmonyRows(run).all(TunnelCallRecord.self) }
    #expect(calls.map(\.call) == ["listed"])
    #expect(calls.first?.requester == nil && calls.first?.conversation == "")
    #expect(calls.first?.input.request.map(FolderListing.matches) == true)
    await harness.close()
  }

  @Test("only a computer which says it limits Bots can be chosen", .timeLimit(.minutes(1)))
  func oldTunnel() async throws {
    let (harness, replica) = try await Self.start()
    try await harness.server.change { run in
      var mac = Self.device("mac", "Mac")
      mac.limitsBots = nil
      mac.mounts = true
      try await HarmonyRows(run).save(mac)
    }
    try await Self.mutate(.botComputer, BotComputerSave(computer: "mac", at: Self.at), on: harness, replica)
    #expect(try await Self.chosen(harness) == nil)
    // Its next heartbeat says so; one from a rolled back agent takes it back.
    for (says, at) in [(true as Bool?, Self.at + 1), (nil, Self.at + 2)] {
      try await Self.mutate(.tunnelSeen, TunnelSeen(device: "mac", at: at, limitsBots: says), on: harness, replica)
      let stored = try await harness.server.change { run in
        try await HarmonyRows(run).find(TunnelDeviceRecord.Key(owner: "ada", device: "mac"))
      }
      #expect(stored?.limitsBots == says)
    }
    await harness.close()
  }

  @Test("deleting a chat stops its sub-agents, which nothing then wakes", .timeLimit(.minutes(1)))
  func deletedParent() async throws {
    let (harness, replica) = try await Self.start()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for (id, parent, state) in [
        ("main", nil, RunState.idle), ("agent", "main", .running), ("under", "agent", .running),
        ("done", "main", .idle),
      ] as [(String, String?, RunState)] {
        var record = ConversationRecord(owner: "ada", conversation: id, title: id, kind: .work, created: 1, updated: 1)
        record.parent = parent
        record.runState = state
        if id == "agent" {
          record.events = [ConversationEvent(event: "e", kind: .subagentReport, text: "done", at: 1)]
        }
        try await rows.save(record)
        try await rows.save(MessageRecord(
          owner: "ada", conversation: id, message: "m-\(id)", parent: nil, role: .assistant, text: "steps",
          state: .sent, created: 1, updated: 1))
      }
    }
    try await Self.mutate(
      .conversationDelete, ConversationTarget(conversation: "main", at: Self.at), on: harness, replica)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      let stops = try await rows.all(CommandRecord.self, where: []).filter { $0.kind == .stop }
      #expect(stops.map(\.conversation).sorted() == ["agent", "under"])
      for id in ["agent", "under", "done"] {
        #expect(try await rows.find(MessageRecord.Key(owner: "ada", conversation: id, message: "m-\(id)")) != nil)
      }
      #expect(try await rows.find(ConversationRecord.Key(owner: "ada", conversation: "agent"))?.events == nil)
      for id in ["agent", "under"] {
        let event = ConversationEvent(event: "late-\(id)", kind: .subagentReport, text: "late", at: Self.at)
        #expect(try await !ConversationEventDelivery.deliver(event, to: id, owner: "ada", rows: rows))
      }
    }
    await harness.close()
  }

  @Test("a computer goes by its name or machine id, and none is none")
  func named() throws {
    let devices = [Self.device("mac", "Mac"), Self.device("studio", "Studio")].map { TunnelDevice($0) }
    #expect(try BotPlace.device(named: "studio", in: devices)?.device == "studio")
    #expect(try BotPlace.device(named: "none", in: devices) == nil)
    #expect(throws: BotPlace.Unknown.self) { try BotPlace.device(named: "pc", in: devices) }
  }
}
