import HarmonyCore
import Testing

/// Replies that do not end in an answer: the user stops them, or the provider
/// fails (docs/DATA.md, Streaming replies and Mutations).
@Suite("Reply endings")
struct ReplyEndingTests {
  @Test("a stop while streaming cancels the reply at once, keeps the partial text and settles every command")
  func stopped() async throws {
    let never = Latch()
    let rig = try await WorkerRig(responses: [
      .stream([
        AnthropicWire.start(inputTokens: 4), AnthropicWire.openText(0),
        AnthropicWire.text(0, "Par"), AnthropicWire.text(0, "tial"),
        .pause(never),
      ])
    ])
    let chat = try await rig.chat("c1")

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await chat.send(command: "k1", message: "m1", text: "hi")
      try await Eventually.until("the partial text to show") {
        try await chat.replies().first?.text == "Partial"
      }

      try await chat.stop(command: "k2")
      // A stop never waits on the lease: the reply settles at once.
      try await Eventually.until("the reply to be cancelled", deadline: .seconds(1)) {
        try await chat.replies().first?.state == .cancelled
      }
    }

    let reply = try #require(try await chat.replies().first)
    #expect(reply.text == "Partial")
    #expect(reply.textStream == nil)
    let reply1 = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k1")))
    let stop = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k2")))
    #expect(reply1.state == .completed)
    #expect(stop.state == .completed)
    let conversation = try #require(try await rig.harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c1")))
    #expect(conversation.runState == .idle)
    #expect(!conversation.unread)
    await rig.harness.close()
  }

  @Test("a stop before any instance starts the reply ends it, and the conversation is idle")
  func stoppedBeforeStarting() async throws {
    // The reply's command belongs to "a", which is gone; "b" would take it
    // over only after the delay, so the stop comes first.
    let command = try #require(ReplyDistributionTests.commandIDs(perMember: 1)["a"]?.first)
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Never"))])
    let chat = try await rig.chat("c1")

    try await withWorkers([rig.worker("b", members: ["a", "b"], takeoverDelay: 600_000)]) {
      try await chat.send(command: command, message: "m1", text: "hi")
      try await chat.stop(command: "k2")
      try await Eventually.until("the stop to end the waiting reply") {
        try await rig.harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c1"))?.runState == .idle
      }
    }

    let reply = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: command)))
    let stop = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k2")))
    #expect(reply.state == .completed)
    #expect(stop.state == .completed)
    #expect(try await chat.replies().isEmpty)
    await rig.harness.close()
  }

  @Test("a failed reply takes its message out of the conversation; the conversation keeps the failure and the message for every device's composer")
  func providerFailure() async throws {
    let rig = try await WorkerRig(responses: [
      .status(500, body: AnthropicWire.failure(type: "api_error", message: "upstream exploded"))
    ])
    let chat = try await rig.chat("c1")
    let key = ConversationRecord.Key(owner: Chat.owner, conversation: "c1")

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await chat.send(command: "k1", message: "m1", text: "hi")
      try await Eventually.until("the conversation to hold the failure") {
        try await rig.harness.find(key)?.failure != nil
      }
    }

    #expect(try await chat.refresh().isEmpty)
    #expect(await rig.provider.requests == 2)
    let command = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k1")))
    #expect(command.state == .failed)
    let conversation = try #require(try await rig.harness.find(key))
    #expect(conversation.failure == command.failure)
    #expect(conversation.unsent == UnsentMessage(text: "hi"))
    #expect(conversation.runState == .idle)
    #expect(conversation.activeLeaf == nil)
    #expect(!conversation.unread)
    await rig.harness.close()
  }

  @Test("sending the message again clears the failure")
  func failureClearedBySend() async throws {
    let rig = try await WorkerRig(responses: [
      .status(500, body: AnthropicWire.failure(type: "api_error", message: "upstream exploded")),
      .status(500, body: AnthropicWire.failure(type: "api_error", message: "upstream exploded")),
      .stream(AnthropicWire.answer("Fine.", inputTokens: 3, outputTokens: 1)),
    ])
    let chat = try await rig.chat("c1")
    let key = ConversationRecord.Key(owner: Chat.owner, conversation: "c1")

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await chat.send(command: "k1", message: "m1", text: "hi")
      try await Eventually.until("the failure") { try await rig.harness.find(key)?.failure != nil }
      try await chat.send(command: "k2", message: "m2", text: "hi")
      try await Eventually.until("the answer") { try await chat.replies().first?.state == .sent }
    }

    let conversation = try #require(try await rig.harness.find(key))
    #expect(conversation.failure == nil)
    #expect(conversation.unsent == nil)
    #expect(try await chat.refresh().map(\.text) == ["hi", "Fine."])
    await rig.harness.close()
  }
}
