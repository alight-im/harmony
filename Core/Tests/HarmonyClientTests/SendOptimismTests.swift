import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

/// Sending shows at once, exactly as the server will store it, and is undone
/// cleanly when the server refuses it.
@MainActor
@Suite("Optimistic sending")
struct SendOptimismTests {
  @Test("retry restores the removed turn with its own quote and files", .timeLimit(.minutes(1)))
  func retryRemovedTurn() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      #expect(await model.send("Original"))
      try await until { model.messages.first?.text == "Original" }
      let original = try #require(model.messages.first?.id)
      try await harness.finishReply(message: "a1", parent: original, text: "Later", at: ClientHarness.at + 1)
      try await until { model.messages.last?.id == "a1" && !model.isReplying }
      let file = AttachmentRecord(attachment: "image", kind: .image, filename: "image.png", mimeType: "image/png", size: 12)
      let failed = UnsentMessage(text: "About the picture", attachments: [file], replyTo: original)
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        var record = try #require(try await rows.find(ConversationRecord.Key(owner: ClientHarness.account, conversation: "c1")))
        record.modelRoute = ModelRoute(provider: "anthropic", model: "claude-fable-5-2")
        record.unsent = failed
        record.failure = "Offline"
        try await rows.save(record)
      }
      try await until { model.unsent == failed }
      let opus = ModelRoute(provider: "anthropic", model: "claude-opus-5-5")
      #expect(await model.retryFailedReply(using: opus, thinking: "high"))
      // The conversation's row arrives apart from its messages.
      try await until {
        model.messages.last?.text == failed.text && model.isSynced && model.conversation?.unsent == nil
      }
      let sent = try #require(model.messages.last)
      #expect(model.conversation?.modelRoute == opus)
      #expect(model.conversation?.thinking == "high")
      #expect(sent.attachments == [file])
      #expect(sent.record.quote?.message == original)
      #expect(sent.record.parent == "a1")
      #expect(model.conversation?.unsent == nil)
      #expect(!(await model.retryFailedReply()))
    }
  }

  @Test("a quote does not fork the conversation or cross a sign-in", .timeLimit(.minutes(1)))
  func quotedReply() async throws {
    let first = try await ClientHarness()
    defer { first.cleanUp() }
    let other = try await ClientHarness()
    defer { other.cleanUp() }
    let model = ConversationModel(id: "c1", connection: first.connection)
    try await first.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      #expect(await model.send("Original"))
      try await until { model.messages.first?.text == "Original" }
      let source = try #require(model.messages.first?.id)
      try await first.finishReply(message: "a1", parent: source, text: "Later", at: ClientHarness.at + 1)
      try await until { model.messages.last?.id == "a1" && !model.isReplying }
      #expect(await model.send("Follow-up", replyingTo: source))
      try await until { model.messages.last?.record.quote?.message == source && model.isSynced }
      let row = try #require(model.messages.last?.record)
      #expect(row.parent == "a1")
      #expect(row.text == "Follow-up")
      #expect(row.textForReply.contains("Original"))
      let same = ConversationModel(id: "c1", connection: first.connection)
      #expect(!same.messages.isEmpty)
      let separate = ConversationModel(id: "c1", connection: other.connection)
      #expect(separate.messages.isEmpty)
      #expect(separate.conversation == nil)
    }
  }

  @Test("a new chat's first message and its waiting reply show before the server answers", .timeLimit(.minutes(1)))
  func newChatShowsAtOnce() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      await harness.transport.hold()
      async let accepted = model.send("hi")
      try await until { model.conversation != nil && model.messages.map(\.text) == ["hi"] && model.isReplying }
      await harness.transport.release()
      #expect(await accepted)
    }
  }

  @Test("a screen that closes during a send and comes back sends the message once", .timeLimit(.minutes(1)))
  func reopenedScreenSendsOnce() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    let message = UUID()
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      await harness.transport.hold()
      let screen = Task { await model.deliver(message) { await model.send("hi") } }
      try await until { !model.messages.isEmpty }
      screen.cancel()
      async let again = model.deliver(message) { await model.send("hi") }
      await harness.transport.release()
      #expect(await again)
      #expect(await screen.value)
      let stored = try await harness.server.change { run in
        try await HarmonyRows(run).all(MessageRecord.self, where: [.equals("owner", ClientHarness.account)])
      }
      #expect(stored.map(\.text) == ["hi"])
    }
  }

  @Test("a sent message shows before anything is saved, with its reply waiting", .timeLimit(.minutes(1)))
  func showsBeforeSaving() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    // Nothing runs this model, so no snapshot can have brought the message.
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: []) {
      await harness.transport.hold()
      async let accepted = model.send("hi")
      try await until { !model.messages.isEmpty }
      #expect(model.conversation == nil)
      #expect(model.shownMessages.map(\.role) == [.user, .assistant])
      #expect(model.isReplying)
      await harness.transport.release()
      #expect(await accepted)
      #expect(model.messages.map(\.text) == ["hi"])
    }
  }

  @Test("a message sent into a conversation shows after the earlier ones, which stay", .timeLimit(.minutes(1)))
  func sendKeepsEarlierMessages() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      #expect(await model.send("hi"))
      try await until { model.messages.first?.text == "hi" }
      let first = try #require(model.messages.first?.id)
      try await harness.finishReply(message: "a1", parent: first, text: "Hello", at: ClientHarness.at + 1)
      try await until { model.messages.map(\.text) == ["hi", "Hello"] && !model.isReplying }

      var shown: [[String]] = []
      await harness.transport.hold()
      async let accepted = model.send("0%")
      try await until {
        shown.append(model.messages.map(\.text))
        return model.messages.map(\.text) == ["hi", "Hello", "0%"] && model.isReplying
      }
      await harness.transport.release()
      #expect(await accepted)
      try await until {
        shown.append(model.messages.map(\.text))
        return model.isSynced && model.conversation?.runState == .queued
      }
      #expect(model.messages.map(\.text) == ["hi", "Hello", "0%"])
      #expect(shown.allSatisfy { $0.starts(with: ["hi", "Hello"]) }, "shown: \(shown)")
    }
  }

  @Test("a message shows at once while the server has not answered that the chat was read", .timeLimit(.minutes(1)))
  func sendWhileUnreadMarkWaits() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      #expect(await model.send("hi"))
      try await until { model.messages.first?.text == "hi" }
      let first = try #require(model.messages.first?.id)
      // Held before the reply lands, so clearing its unread mark gets no answer.
      await harness.transport.hold()
      try await harness.finishReply(message: "a1", parent: first, text: "Hello", at: ClientHarness.at + 1)
      try await until { model.messages.map(\.text) == ["hi", "Hello"] && !model.isReplying }
      async let accepted = model.send("next")
      try await until { model.messages.map(\.text) == ["hi", "Hello", "next"] && model.isReplying }
      await harness.transport.release()
      #expect(await accepted)
      try await until { model.conversation?.unread == false && model.isSynced }
    }
  }

  @Test("a reply the server is answering again shows waiting, never failed under a running composer", .timeLimit(.minutes(1)))
  func recoveredReplyShowsWaiting() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await model.run() }]) {
      try await until { model.isSynced }
      #expect(await model.send("hi"))
      try await until { model.messages.first?.text == "hi" }
      let sent = try #require(model.messages.first?.id)
      // What recovery writes when the instance answering dies: the partial
      // reply failed and kept as an earlier version, the command queued
      // again, the branch back on the message (docs/DATA.md, Worker).
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        try await rows.save(
          MessageRecord(owner: ClientHarness.account, conversation: "c1", message: "dead", parent: sent, role: .assistant,
                        text: "", state: .failed, created: ClientHarness.at + 1, updated: ClientHarness.at + 2))
        var conversation = try #require(try await rows.find(ConversationRecord.Key(owner: ClientHarness.account, conversation: "c1")))
        conversation.runState = .queued
        conversation.activeLeaf = sent
        try await rows.save(conversation)
      }
      try await until { model.shownMessages.count == 2 }
      #expect(model.isReplying)
      #expect(model.messages.map(\.text) == ["hi"])
      #expect(model.shownMessages.last?.isStreaming == true, "the reply shows as waiting, not failed")
      #expect(model.shownMessages.allSatisfy { $0.record.state != .failed })
    }
  }
}
