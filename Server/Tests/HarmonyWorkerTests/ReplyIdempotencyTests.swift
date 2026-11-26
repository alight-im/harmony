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
