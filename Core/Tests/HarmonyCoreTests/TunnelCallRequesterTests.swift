import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// Who a tunnel call is made for, as the server writes it on the call.
@Suite("Who a tunnel call is made for")
struct TunnelCallRequesterTests {
  static let at: Int64 = 1_763_000_000_000

  /// A review of ada's, asked for by ada or, with `hook`, by a service.
  private static func review(_ id: String, hook: Bool) -> CodeReviewRecord {
    let choice = ReviewerChoice(model: ModelRoute(provider: "anthropic", model: "made-up"))
    var review = CodeReviewRecord(
      owner: "ada", review: id, reference: ChangeReference(system: "cairn", repository: "tessera", change: id),
      settings: ReviewSettingsRecord(owner: "ada", reviewers: [choice], judge: choice, folder: "w", updated: at),
      folder: "w", at: at)
    if hook {
      review.origin = HookOrigin(hook: "hook-\(id)", actor: "cairn", subject: "someone", organization: "o-elsewhere", seat: nil)
    }
    return review
  }

  private static func conversation(_ id: String, parent: String? = nil, review: String? = nil) -> ConversationRecord {
    var record = ConversationRecord(owner: "ada", conversation: id, title: id, created: at, updated: at)
    record.parent = parent
    record.review = review
    return record
  }

  /// ada's conversations: her own chat and its sub-agent, a session of a
  /// review she asked for, a session of a review a service's hook asked for
  /// and that session's sub-agent, and a session whose review is gone.
  private static func seed(_ rows: HarmonyRows) async throws {
    try await rows.save(review("own-review", hook: false))
    try await rows.save(review("hook-review", hook: true))
    for record in [
      conversation("chat"), conversation("chat-agent", parent: "chat"),
      conversation("own-session", review: "own-review"),
      conversation("hook-session", review: "hook-review"), conversation("hook-agent", parent: "hook-session"),
      conversation("lost-session", review: "gone-review"), conversation("orphan", parent: "gone"),
    ] {
      try await rows.save(record)
    }
  }

  @Test(
    "a conversation's calls are made for whoever it works for",
    arguments: [
      ("chat", TunnelCallRequester.account), ("chat-agent", .account), ("own-session", .account),
      ("hook-session", .delegate), ("hook-agent", .delegate),
      ("lost-session", nil), ("orphan", nil), ("never-made", nil), ("", nil),
    ] as [(String, TunnelCallRequester?)])
  func conversations(conversation: String, expected: TunnelCallRequester?) async throws {
    let harness = try await SyncHarness()
    let found = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await Self.seed(rows)
      return try await TunnelCallRequester.of(conversation: conversation, owner: "ada", rows: rows)
    }
    #expect(found == expected)
    // Another account's conversations say nothing about this one's.
    let elsewhere = try await harness.server.change { run in
      try await TunnelCallRequester.of(conversation: conversation, owner: "bob", rows: HarmonyRows(run))
    }
    #expect(elsewhere == nil)
    await harness.close()
  }

  @Test("a sub-agent nested deeper than the limit is made for nobody established")
  func deepNesting() async throws {
    let harness = try await SyncHarness()
    let found = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(Self.conversation("level-0"))
      for level in 1...(TunnelCallRequester.deepestParent + 1) {
        try await rows.save(Self.conversation("level-\(level)", parent: "level-\(level - 1)"))
      }
      return [
        try await TunnelCallRequester.of(conversation: "level-\(TunnelCallRequester.deepestParent)", owner: "ada", rows: rows),
        try await TunnelCallRequester.of(conversation: "level-\(TunnelCallRequester.deepestParent + 1)", owner: "ada", rows: rows),
      ]
    }
    #expect(found == [.account, nil])
    await harness.close()
  }

  @Test("a script the account runs itself is made for the account", .timeLimit(.minutes(1)))
  func ownScript() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(TunnelDeviceRecord(
        owner: "ada", device: "mac", name: "Mac", platform: .macOS, keyHash: "h", seen: Self.at, created: Self.at))
      try await rows.save(WorkFolderRecord(owner: "ada", folder: "w", path: "/work", device: "mac"))
    }
    let id = try await replica.mutate(
      name: HarmonyMutationName.tunnelScriptRun.rawValue,
      arguments: try ValueEncoder().encode(
        TunnelScriptRun(call: "script", device: "mac", folder: "/work", script: "print(1)", timeout: nil, at: Self.at)))
    #expect(SyncHarness.outcome(id, in: try await harness.sync(replica)) == .value(.text("script")))
    let stored = try await harness.server.change { run in
      try await HarmonyRows(run).find(TunnelCallRecord.Key(owner: "ada", call: "script"))
    }
    #expect(stored?.requester == .account)
    await harness.close()
  }

  @Test(
    "a call forwarded to another machine is made for whoever the forwarding call was made for",
    .timeLimit(.minutes(1)),
    arguments: [
      ("own", TunnelCallRequester.account), ("hooked", .delegate), ("unsaid", nil), ("bobs", nil), ("never-made", nil),
      (nil, nil),
    ] as [(String?, TunnelCallRequester?)])
  func forwarded(source: String?, expected: TunnelCallRequester?) async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for device in ["mac", "desk"] {
        try await rows.save(TunnelDeviceRecord(
          owner: "ada", device: device, name: device, platform: .macOS, keyHash: "h", seen: Self.at, created: Self.at))
      }
      let calls: [(owner: String, call: String, requester: TunnelCallRequester?)] = [
        ("ada", "own", .account), ("ada", "hooked", .delegate), ("ada", "unsaid", nil), ("bob", "bobs", .account),
      ]
      for (owner, call, requester) in calls {
        var input = TunnelCallInput(tool: .runScript, script: "print(1)")
        input.requester = requester?.rawValue
        try await rows.save(TunnelCallRecord(
          owner: owner, call: call, device: "mac", conversation: "", input: input, folder: "", state: .running,
          created: Self.at, updated: Self.at))
      }
    }
    let id = try await replica.mutate(
      name: HarmonyMutationName.tunnelRelay.rawValue,
      arguments: try ValueEncoder().encode(TunnelRelay(
        call: "forwarded", machine: TunnelDeviceRecord.machine(of: "desk"), conversation: nil, request: Data([1]),
        timeout: 30, at: Self.at, source: source)))
    #expect(SyncHarness.outcome(id, in: try await harness.sync(replica)) == .value(.text("forwarded")))
    let stored = try await harness.server.change { run in
      try await HarmonyRows(run).find(TunnelCallRecord.Key(owner: "ada", call: "forwarded"))
    }
    #expect(stored?.device == "desk")
    #expect(stored?.requester == expected)
    await harness.close()
  }

  @Test("a requester this build does not know reads as not established")
  func unknownRequester() {
    var input = TunnelCallInput(tool: .hostCall)
    input.requester = "someone-new"
    let record = TunnelCallRecord(
      owner: "ada", call: "c", device: "mac", conversation: "", input: input, folder: "", created: Self.at, updated: Self.at)
    #expect(record.requester == nil)
  }
}
