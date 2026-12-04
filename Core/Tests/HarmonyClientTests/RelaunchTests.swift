import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

/// What the app shows after it quits and opens again over the replica it
/// kept on disk.
@MainActor
@Suite("Relaunch")
struct RelaunchTests {
  @Test("a conversation opened before shows its messages after a relaunch", .timeLimit(.minutes(1)))
  func conversationAfterRelaunch() async throws {
    let first = try await ClientHarness()
    defer { first.cleanUp() }
    try await first.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(ConversationRecord(
        owner: ClientHarness.account, conversation: "c1", title: "c1", created: ClientHarness.at, updated: ClientHarness.at))
      try await rows.save(MessageRecord(
        owner: ClientHarness.account, conversation: "c1", message: "m1", parent: nil, role: .user, text: "hi",
        state: .sent, created: ClientHarness.at, updated: ClientHarness.at))
      try await rows.save(MessageRecord(
        owner: ClientHarness.account, conversation: "c1", message: "m2", parent: "m1", role: .assistant, text: "hello",
        state: .sent, created: ClientHarness.at + 1, updated: ClientHarness.at + 1))
    }
    let list = ConversationListModel(connection: first.connection)
    let opened = ConversationModel(id: "c1", connection: first.connection)
    try await first.running(alongside: [{ await list.run() }, { await opened.run() }]) {
      do {
        try await until { list.isSynced && opened.conversation != nil && opened.messages.map(\.text) == ["hi", "hello"] && opened.isSynced }
      } catch {
        Issue.record("first launch: conversation \(opened.conversation != nil), messages \(opened.messages.map(\.text)), synced \(opened.isSynced)")
        throw error
      }
    }

    // The app closes the replica when the account's run ends.
    try await first.connection.close()
    let second = try await first.relaunched()
    let relaunchedList = ConversationListModel(connection: second.connection)
    let elapsed = await ContinuousClock().measure {
      await relaunchedList.loadLocalPage(owner: ClientHarness.account)
    }
    print("Local sidebar before transport \(elapsed)")
    #expect(relaunchedList.conversations.map(\.conversation) == ["c1"])
    #expect(!relaunchedList.isSynced)
    #expect(await second.tokens.requests == 0)
    let reopened = ConversationModel(id: "c1", connection: second.connection)
    try await second.running(alongside: [{ await relaunchedList.run() }]) {
      do { try await until { relaunchedList.isSynced } } catch {
        Issue.record("relaunch: list never synced, \(relaunchedList.conversations.count) conversations")
        throw error
      }
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { await reopened.run() }
        defer { group.cancelAll() }
        do {
          try await until { reopened.conversation != nil && reopened.messages.map(\.text) == ["hi", "hello"] }
        } catch {
          Issue.record("relaunch: conversation \(reopened.conversation != nil), messages \(reopened.messages.map(\.text)), synced \(reopened.isSynced)")
          throw error
        }
      }
    }
  }

  @Test("a replica whose storage is corrupt is started again empty")
  func corruptReplicaStartsAgain() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "harmony-corrupt-\(UUID().uuidString)")
    defer {
      do {
        try FileManager.default.removeItem(at: directory)
      } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // A store whose manifest is not one: opening it reports corrupt storage.
    let replica = try await Replica.harmony(in: directory)
    try await replica.close()
    let manifests = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("MANIFEST") }
    for name in manifests { try Data("not a manifest".utf8).write(to: directory.appending(path: name)) }

    let reopened = try await Replica.harmony(in: directory)
    #expect(try await reopened.clientID() == .zero)
    try await reopened.close()
  }
}
