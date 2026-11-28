import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// Every conversation is made with its computer and folder (docs/DATA.md,
/// Where a conversation works).
@Suite("Where a conversation works")
struct ConversationWorkPlaceTests {
  static let at: Int64 = 1_763_000_000_000

  /// Sends the first message of chat `conversation` with `folder` and
  /// `device`, and answers the conversation's row.
  private static func newChat(
    _ conversation: String, folder: String?, device: String?, folders: [WorkFolderRecord]
  ) async throws -> ConversationRecord? {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      for folder in folders { try await HarmonyRows(run).save(folder) }
    }
    let replica = try await harness.replica("ada")
    _ = try await replica.mutate(name: HarmonyMutationName.send.rawValue, arguments: try ValueEncoder().encode(
      SendMessage(
        command: "k1", conversation: conversation,
        newConversation: NewConversation(title: "Chat", folder: folder, device: device),
        message: "m1", parent: nil, text: "hello", at: Self.at)))
    _ = try await harness.sync(replica)
    let record = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: conversation))
    }
    await harness.close()
    return record
  }

  @Test("a chat keeps the folder and computer it was made with", .timeLimit(.minutes(1)))
  func chatKeepsItsPlace() async throws {
    let chat = try await Self.newChat(
      "c1", folder: "/work/app", device: "mac",
      folders: [WorkFolderRecord(owner: "ada", folder: "f1", path: "/work/app", device: "mac")])
    #expect(chat?.kind == .chat)
    #expect(chat?.folder == "/work/app")
    #expect(chat?.device == "mac")
  }

  @Test("an app that names no computer gets its folder's", .timeLimit(.minutes(1)))
  func olderAppsGetTheFoldersComputer() async throws {
    let onMac = try await Self.newChat(
      "c1", folder: "/work/app", device: nil,
      folders: [WorkFolderRecord(owner: "ada", folder: "f1", path: "/work/app", device: "mac")])
    #expect(onMac?.device == "mac")
    let onCloud = try await Self.newChat(
      "c2", folder: "/work/app", device: nil,
      folders: [
        WorkFolderRecord(owner: "ada", folder: "f1", path: "/work/app", device: "mac"),
        WorkFolderRecord(owner: "ada", folder: "f2", path: "/work/app"),
      ])
    #expect(onCloud?.device == nil)
  }
}
