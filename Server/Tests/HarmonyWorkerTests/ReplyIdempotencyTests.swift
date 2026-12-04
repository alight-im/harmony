import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

/// `SyncServer.mutate` is not deduplicated, so every worker step is safe to
/// run twice, and only one claim of a command wins.
@Suite("Reply step idempotency")
struct ReplyIdempotencyTests {
  /// A rig with `k1` queued on conversation `c1`.
  static func queued() async throws -> (WorkerRig, CommandRecord) {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Never"))])
    let chat = try await rig.chat("c1")
    try await chat.send(command: "k1", message: "m1", text: "hi")
    let command = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k1")))
    return (rig, command)
  }

  @Test("only the owner's assistant message can resume a transcript, even when a user message has the same id")
  func transcriptOwnership() async throws {
    let harness = try await SyncHarness()
    let server = harness.server
    func reply(owner: String, message: String, parent: String?, answer: String) async throws -> ReplyStart {
      let send = SendMessage(
        command: message, conversation: "shared-id",
        newConversation: parent == nil ? NewConversation(title: "Chat") : nil,
        message: message, parent: parent, text: "Question", at: Chat.now())
      try await server.change { run in
        _ = try await SendMutations.record(send, owner: owner, rows: HarmonyRows(run))
      }
      let command = try #require(try await harness.find(CommandRecord.Key(owner: owner, command: message)))
      let start = try #require(try await ReplySteps.claim(command, reply: answer, instance: "a", at: Chat.now(), on: server))
      try await ReplySteps.finish(start, as: .completed(text: "Done", usage: nil, model: nil, charge: nil), at: Chat.now(), on: server)
      return start
    }

    let personal = try await reply(owner: "personal", message: "first", parent: nil, answer: "personal-reply")
    let work = try await reply(owner: "work", message: personal.reply, parent: nil, answer: "work-reply")
    let collision = try await reply(owner: "work", message: "second", parent: personal.reply, answer: "another-reply")
    #expect(collision.base == nil)
    let continued = try await reply(owner: "work", message: "third", parent: work.reply, answer: "continued-reply")
    #expect(continued.base == work.reply)
    await harness.close()
  }

  @Test("of many claims of one command exactly one wins")
  func oneClaimWins() async throws {
    let (rig, command) = try await Self.queued()
    let server = rig.harness.server
    let winners = try await withThrowingTaskGroup(of: ReplyStart?.self) { group in
      for instance in ["a", "b", "c", "d"] {
        group.addTask { try await ReplySteps.claim(command, reply: "reply-\(instance)", instance: instance, at: Chat.now(), on: server) }
      }
      var winners: [ReplyStart] = []
      for try await start in group { if let start { winners.append(start) } }
      return winners
    }
    #expect(winners.count == 1)
    let stored = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k1")))
    #expect(stored.state == .running)
    #expect(stored.instance == winners.first?.command.instance)
    await rig.harness.close()
  }

  @Test("appending the same sequence twice keeps one chunk, and an ended stream takes no more")
  func appendRepeats() async throws {
    let (rig, command) = try await Self.queued()
    let server = rig.harness.server
    let start = try #require(try await ReplySteps.claim(command, reply: "r1", instance: "a", at: Chat.now(), on: server))

    try await ReplySteps.append("Hel", to: start.textStream, sequence: 0, on: server)
    try await ReplySteps.append("Hel", to: start.textStream, sequence: 0, on: server)
    try await ReplySteps.append("lo", to: start.textStream, sequence: 1, on: server)
    try await ReplySteps.append("lo", to: start.textStream, sequence: 1, on: server)
    try await ReplySteps.finish(start, as: .completed(text: nil, usage: nil, model: nil, charge: nil), at: Chat.now(), on: server)
    try await ReplySteps.append("late", to: start.textStream, sequence: 2, on: server)

    let reply = try #require(try await rig.harness.find(start.replyKey))
    #expect(reply.text == "Hello")
    await rig.harness.close()
  }

  @Test("finishing twice changes nothing the second time")
  func finishRepeats() async throws {
    let (rig, command) = try await Self.queued()
    let server = rig.harness.server
    let start = try #require(try await ReplySteps.claim(command, reply: "r1", instance: "a", at: Chat.now(), on: server))
    try await ReplySteps.append("Answer", to: start.textStream, sequence: 0, on: server)
    let usage = MessageUsage(input: 3, output: 2)

    try await ReplySteps.finish(start, as: .completed(text: nil, usage: usage, model: nil, charge: nil), at: 1_000, on: server)
    try await ReplySteps.finish(start, as: .failed("late"), at: 2_000, on: server)
    try await ReplySteps.finish(start, as: .cancelled, at: 3_000, on: server)

    let reply = try #require(try await rig.harness.find(start.replyKey))
    #expect(reply.state == .sent)
    #expect(reply.text == "Answer")
    #expect(reply.usage == usage)
    #expect(reply.failure == nil)
    #expect(reply.updated == 1_000)
    let stored = try #require(try await rig.harness.find(start.command.key))
    #expect(stored.state == .completed)
    let conversation = try #require(try await rig.harness.find(start.conversationKey))
    #expect(conversation.lastReply == 1_000)
    await rig.harness.close()
  }

  @Test("events arriving after the final read start a subsequent reply")
  func eventAtFinalization() async throws {
    let (rig, command) = try await Self.queued()
    let server = rig.harness.server
    let start = try #require(try await ReplySteps.claim(command, reply: "r1", instance: "a", at: 100, on: server))
    let output = ConversationEvent(event: "late-output", kind: .monitorOutput, source: "job", text: "line", at: 101)
    let pending = ConversationEvent(event: "late-report", kind: .subagentReport, text: "Finished", at: 102)
    try await server.change { run in
      _ = try await ConversationEventDelivery.deliver(output, to: "c1", owner: Chat.owner, rows: HarmonyRows(run))
      _ = try await ConversationEventDelivery.deliver(pending, to: "c1", owner: Chat.owner, rows: HarmonyRows(run))
    }

    try await ReplySteps.finish(start, as: .completed(text: "Done", usage: nil, model: nil, charge: nil), at: 103, on: server)
    try await ReplySteps.finish(start, as: .completed(text: "Done", usage: nil, model: nil, charge: nil), at: 104, on: server)

    let conversation = try #require(try await rig.harness.find(start.conversationKey))
    #expect(conversation.runState == .queued)
    #expect(conversation.events == nil)
    let message = try #require(try await rig.harness.find(
      MessageRecord.Key(owner: Chat.owner, conversation: "c1", message: "event:late-report")))
    #expect(message.parent == "r1")
    #expect(message.parts.compactMap(\.event) == [output, pending])
    let next = try #require(try await rig.harness.find(
      CommandRecord.Key(owner: Chat.owner, command: "reply:event:late-report")))
    #expect(next.state == .queued)
    await rig.harness.close()
  }

  @Test("non-waking output at finalization is shown but does not start a reply")
  func outputAtFinalization() async throws {
    let (rig, command) = try await Self.queued()
    let server = rig.harness.server
    let start = try #require(try await ReplySteps.claim(command, reply: "r1", instance: "a", at: 100, on: server))
    let output = ConversationEvent(event: "output", kind: .monitorOutput, source: "job", text: "line", at: 101)
    try await server.change { run in
      _ = try await ConversationEventDelivery.deliver(output, to: "c1", owner: Chat.owner, rows: HarmonyRows(run))
    }

    try await ReplySteps.finish(start, as: .completed(text: "Done", usage: nil, model: nil, charge: nil), at: 102, on: server)
    let conversation = try #require(try await rig.harness.find(start.conversationKey))
    #expect(conversation.runState == .idle)
    #expect(conversation.events?.first?.displayed == true)
    let message = try #require(try await rig.harness.find(
      MessageRecord.Key(owner: Chat.owner, conversation: "c1", message: "event:output")))
    #expect(message.parts.compactMap(\.event) == [output])
    await rig.harness.close()
  }

  @Test("an event reply does not discard the failed user message")
  func eventAfterFailedReply() async throws {
    let (rig, command) = try await Self.queued()
    let server = rig.harness.server
    let start = try #require(try await ReplySteps.claim(command, reply: "r1", instance: "a", at: 100, on: server))
    let report = ConversationEvent(event: "report", kind: .subagentReport, text: "Finished", at: 101)
    try await server.change { run in
      _ = try await ConversationEventDelivery.deliver(report, to: "c1", owner: Chat.owner, rows: HarmonyRows(run))
    }
    try await ReplySteps.finish(start, as: .failed("model failed"), at: 102, on: server)
    let nextCommand = try #require(try await rig.harness.find(
      CommandRecord.Key(owner: Chat.owner, command: "reply:event:report")))
    let eventReply = try #require(try await ReplySteps.claim(nextCommand, reply: "r2", instance: "a", at: 103, on: server))
    try await ReplySteps.finish(eventReply, as: .completed(text: "Noted", usage: nil, model: nil, charge: nil), at: 104, on: server)

    let conversation = try #require(try await rig.harness.find(start.conversationKey))
    #expect(conversation.failure == "model failed")
    #expect(conversation.unsent == UnsentMessage(text: "hi"))
    await rig.harness.close()
  }

  @Test("a late finish does not overwrite a reply that recovery already failed")
  func finishAfterRecovery() async throws {
    let (rig, command) = try await Self.queued()
    let server = rig.harness.server
    let start = try #require(try await ReplySteps.claim(command, reply: "r1", instance: "a", at: 1, on: server))
    try await ReplySteps.append("Par", to: start.textStream, sequence: 0, on: server)
    try await WorkerRecovery.recover(instance: nil, expiry: 5_000, now: Chat.now(), on: server)

    try await ReplySteps.finish(start, as: .completed(text: "Zombie", usage: nil, model: nil, charge: nil), at: Chat.now(), on: server)

    let reply = try #require(try await rig.harness.find(start.replyKey))
    #expect(reply.state == .failed)
    #expect(reply.text == "Par")
    let stored = try #require(try await rig.harness.find(start.command.key))
    #expect(stored.state == .queued)
    await rig.harness.close()
  }
}
