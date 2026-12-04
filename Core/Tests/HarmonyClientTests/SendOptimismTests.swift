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
