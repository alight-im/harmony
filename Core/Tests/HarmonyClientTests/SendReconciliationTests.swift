import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

/// What happens to an optimistic send once the server answers: the server's
/// copy takes the local one's place without a second bubble, a refusal undoes
/// it and says why, and a failed reply comes back to be sent again.
@MainActor
@Suite("Send reconciliation")
struct SendReconciliationTests {
  @Test("a sent message shows at once and the server's copy replaces it without a duplicate", .timeLimit(.minutes(1)))
  func serverCopyReplacesTheLocalOne() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      var shown: [[String]] = []
      await harness.transport.hold()
      async let accepted = model.send("hi")
      // Before the server has seen the request.
      try await until { model.messages.map(\.text) == ["hi"] }
      let local = try #require(model.messages.first?.id)
      await harness.transport.release()
      #expect(await accepted)
      try await until {
        shown.append(model.messages.map(\.text))
        return model.isSynced && model.conversation?.runState == .queued
      }
      try await harness.finishReply(message: "a1", parent: local, text: "Hello", at: ClientHarness.at + 1)
      try await until {
        shown.append(model.messages.map(\.text))
        return model.messages.map(\.text) == ["hi", "Hello"] && !model.isReplying
      }

      #expect(model.messages.first?.id == local, "the server keeps the id the device made")
      #expect(shown.allSatisfy { $0.filter { $0 == "hi" }.count == 1 }, "shown: \(shown)")
      let stored = try await harness.server.change { run in
        try await HarmonyRows(run).all(MessageRecord.self, where: [.equals("owner", ClientHarness.account)])
          .filter { $0.conversation == "c1" && $0.role == .user }
      }
      #expect(stored.map(\.message) == [local])
    }
  }

  @Test("a send the server refuses is undone with the reason, and sending again shows it once", .timeLimit(.minutes(1)))
  func refusedSendIsUndoneAndSendsAgain() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      #expect(await model.send("one"))
      try await until { model.messages.first?.text == "one" }
      let first = try #require(model.messages.first?.id)
      try await harness.finishReply(message: "a1", parent: first, text: "Hello", at: ClientHarness.at + 1)
      try await until { model.messages.map(\.text) == ["one", "Hello"] && !model.isReplying }

      // The device still thinks the conversation is idle and shows the
      // message; meanwhile another device has started a reply.
      await harness.transport.hold()
      async let accepted = model.send("two")
      try await until { model.messages.map(\.text) == ["one", "Hello", "two"] }
      try await setRunState(.running, in: harness)
      await harness.transport.release()

      #expect(await accepted == false)
      #expect(model.failure as? HarmonyError == .replyAlreadyRunning)
      try await until { model.messages.map(\.text) == ["one", "Hello"] }

      try await setRunState(.idle, in: harness)
      try await until { !model.isReplying }
      model.dismissFailure()
      #expect(await model.send("two"))
      try await until { model.isSynced && model.conversation?.runState == .queued }
      #expect(model.messages.map(\.text) == ["one", "Hello", "two"])
      #expect(model.failure == nil)
    }
  }

  @Test("a failed reply shows its failure and message, and sending it again answers it", .timeLimit(.minutes(1)))
  func failedReplyComesBackToSendAgain() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      #expect(await model.send("hi"))
      try await until { model.isSynced && model.conversation?.runState == .queued }
      let sent = try #require(model.messages.first?.id)

      // What the worker writes when a reply fails before it starts: the
      // message taken out of the conversation and kept on it, with why.
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        try await rows.remove(MessageRecord.Key(owner: ClientHarness.account, conversation: "c1", message: sent))
        var conversation = try #require(
          try await rows.find(ConversationRecord.Key(owner: ClientHarness.account, conversation: "c1")))
        conversation.runState = .idle
        conversation.failure = "the provider is unavailable"
        conversation.unsent = UnsentMessage(text: "hi")
        conversation.activeLeaf = nil
        try await rows.save(conversation)
      }
      // The row and the messages arrive as separate snapshots.
      try await until { model.replyFailure != nil && model.messages.isEmpty }
      #expect(model.replyFailure == "the provider is unavailable")
      #expect(model.unsent?.text == "hi")

      // The composer puts the message back; sending it clears the failure at
      // once and shows the message a single time.
      let unsent = try #require(model.unsent?.text)
      await harness.transport.hold()
      async let accepted = model.send(unsent)
      try await until { model.messages.map(\.text) == ["hi"] && model.replyFailure == nil && model.unsent == nil }
      await harness.transport.release()
      #expect(await accepted)
      try await until { model.isSynced && model.conversation?.runState == .queued }
      #expect(model.messages.map(\.text) == ["hi"])
      #expect(model.isReplying)
    }
  }

  @Test("a conversation warm on another account's connection never makes a new chat look existing", .timeLimit(.minutes(1)))
  func warmConversationsStayWithTheirConnection() async throws {
    let other = try await ClientHarness()
    defer { other.cleanUp() }
    let shared = "shared-\(UUID().uuidString)"
    let elsewhere = ConversationModel(id: shared, connection: other.connection)
    try await other.running(alongside: [{ await elsewhere.run() }]) {
      try await until { elsewhere.isSynced }
      #expect(await elsewhere.send("from the other account"))
      try await until { elsewhere.conversation != nil && elsewhere.isSynced }
    }

    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: shared, connection: harness.connection)
    #expect(model.conversation == nil)
    #expect(model.messages.isEmpty)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      #expect(await model.send("hi"))
      try await until { model.isSynced && model.conversation?.runState == .queued }
      #expect(model.messages.map(\.text) == ["hi"])
    }
  }

  /// Sets `c1`'s run state on the server, as the worker or another device would.
  private func setRunState(_ state: RunState, in harness: ClientHarness) async throws {
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      var conversation = try #require(
        try await rows.find(ConversationRecord.Key(owner: ClientHarness.account, conversation: "c1")))
      conversation.runState = state
      try await rows.save(conversation)
    }
  }
}
