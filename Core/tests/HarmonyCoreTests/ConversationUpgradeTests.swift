import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// A chat switches to Work once, keeping its row (docs/DATA.md, Chats that
/// switch to Work).
@Suite("Chats that switch to Work")
struct ConversationUpgradeTests {
  static let at: Int64 = 1_763_000_000_000

  /// A harness whose account `ada` has the chat `c1` (its last message `m1`)
  /// and the Work folder `/work/app` on the computer `mac`.
  private static func harness() async throws -> SyncHarness {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      var chat = ConversationRecord(owner: "ada", conversation: "c1", title: "Chat", created: at, updated: at)
      chat.activeLeaf = "m1"
      try await rows.save(chat)
      try await rows.save(WorkFolderRecord(owner: "ada", folder: "f1", path: "/work/app", device: "mac"))
    }
    return harness
  }

  private static func chat(_ harness: SyncHarness, _ id: String = "c1") async throws -> ConversationRecord? {
    try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: id))
    }
  }

  @Test("the person switches a chat to Work in a folder, after the branch on screen", .timeLimit(.minutes(1)))
  func personSwitches() async throws {
    let harness = try await Self.harness()
    let replica = try await harness.replica("ada")
    let upgrade = try await replica.mutate(
      name: HarmonyMutationName.conversationUpgrade.rawValue,
      arguments: try ValueEncoder().encode(ConversationUpgrade(conversation: "c1", folder: "/work/app", at: Self.at + 5)))
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(upgrade, in: events) != nil)
    let chat = try await Self.chat(harness)
    #expect(chat?.kind == .work)
    #expect(chat?.folder == "/work/app")
    #expect(chat?.upgrade == WorkUpgrade(by: .person, after: "m1", at: Self.at + 5))
    await harness.close()
  }

  @Test("only a chat switches, and only into one of the owner's Work folders", .timeLimit(.minutes(1)))
  func refusals() async throws {
    let harness = try await Self.harness()
    let replica = try await harness.replica("ada")
    let unknown = try await replica.mutate(
      name: HarmonyMutationName.conversationUpgrade.rawValue,
      arguments: try ValueEncoder().encode(ConversationUpgrade(conversation: "c1", folder: "/elsewhere", at: Self.at + 1)))
    var events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(unknown, in: events) == .failure("no Work folder /elsewhere"))
    #expect(try await Self.chat(harness)?.kind == .chat)

    let cloud = try await replica.mutate(
      name: HarmonyMutationName.conversationUpgrade.rawValue,
      arguments: try ValueEncoder().encode(ConversationUpgrade(conversation: "c1", folder: nil, at: Self.at + 2)))
    let again = try await replica.mutate(
      name: HarmonyMutationName.conversationUpgrade.rawValue,
      arguments: try ValueEncoder().encode(ConversationUpgrade(conversation: "c1", folder: nil, at: Self.at + 3)))
    events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(again, in: events) == .failure("only a chat can switch to Work"))
    #expect(SyncHarness.outcome(cloud, in: events) != .failure("only a chat can switch to Work"))
    let chat = try await Self.chat(harness)
    #expect(chat?.kind == .work)
    #expect(chat?.folder == nil)
    await harness.close()
  }

  @Test("the default folder is the chat's own, else the latest Work conversation's", .timeLimit(.minutes(1)))
  func defaultFolder() async throws {
    let harness = try await Self.harness()
    let folders = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      let bare = ConversationRecord(owner: "ada", conversation: "c2", title: "Bare", created: Self.at, updated: Self.at)
      let before = try await ConversationUpgradeMutations.defaultFolder(for: bare, rows: rows)
      try await rows.save(ConversationRecord(
        owner: "ada", conversation: "w1", title: "Work", kind: .work, folder: "/work/app",
        created: Self.at, updated: Self.at + 9))
      let after = try await ConversationUpgradeMutations.defaultFolder(for: bare, rows: rows)
      var own = bare
      own.folder = "/work/app"
      let mine = try await ConversationUpgradeMutations.defaultFolder(for: own, rows: rows)
      return [before, after, mine]
    }
    #expect(folders == [nil, "/work/app", "/work/app"])
    await harness.close()
  }
}
