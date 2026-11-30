import HarmonyCore
import Testing

@testable import HarmonyWorker

/// Work left behind by an instance that stopped is put back and finished by
/// another (docs/DATA.md, Worker).
@Suite("Reply recovery")
struct ReplyRecoveryTests {
  static let owner = Chat.owner

  /// Leaves `command` running for `instance` the way a dead worker would, with
  /// a half-streamed reply, and returns the dead reply's start.
  static func abandon(
    _ command: String, instance: String, leaseAt: Int64, in rig: WorkerRig
  ) async throws -> ReplyStart {
    let queued = try #require(try await rig.harness.find(CommandRecord.Key(owner: owner, command: command)))
    let start = try #require(
      try await ReplySteps.claim(queued, reply: "dead-reply", instance: instance, at: leaseAt, on: rig.harness.server))
    try await ReplySteps.append("Par", to: start.textStream, sequence: 0, on: rig.harness.server)
    try await ReplySteps.append("tial", to: start.textStream, sequence: 1, on: rig.harness.server)
    return start
  }

  @Test("a command whose lease expired is requeued, its streaming reply failed with its text kept and off the branch on screen")
  func expiredLease() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Recovered"))])
    let chat = try await rig.chat("c1")
    try await chat.send(command: "k1", message: "m1", text: "hi")
    let dead = try await Self.abandon("k1", instance: "dead", leaseAt: 1, in: rig)

    try await WorkerRecovery.recover(instance: nil, expiry: 5_000, now: Chat.now(), on: rig.harness.server)

    let command = try #require(try await rig.harness.find(CommandRecord.Key(owner: Self.owner, command: "k1")))
    #expect(command.state == .queued)
    #expect(command.instance == nil)
    #expect(command.lease == nil)
    let message = try #require(try await rig.harness.find(dead.replyKey))
    #expect(message.state == .failed)
    #expect(message.failure != nil)
    #expect(message.text == "Partial")
    #expect(message.textStream == nil)
    #expect(message.thinkingStream == nil)
    let conversation = try #require(try await rig.harness.find(dead.conversationKey))
    #expect(conversation.runState == .queued)
    // Queued, so the screen shows the message waiting for its reply, never
    // the failed reply with the composer still running.
    #expect(conversation.activeLeaf == "m1")
    await rig.harness.close()
  }

  @Test("a command whose lease is still fresh is left to the instance running it")
  func freshLease() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Never"))])
    let chat = try await rig.chat("c1")
    try await chat.send(command: "k1", message: "m1", text: "hi")
    let live = try await Self.abandon("k1", instance: "alive", leaseAt: Chat.now(), in: rig)

    try await WorkerRecovery.recover(instance: nil, expiry: 600_000, now: Chat.now(), on: rig.harness.server)

    let command = try #require(try await rig.harness.find(CommandRecord.Key(owner: Self.owner, command: "k1")))
    #expect(command.state == .running)
    #expect(try await rig.harness.find(live.replyKey)?.state == .streaming)
    await rig.harness.close()
  }

  @Test("a second instance takes over a requeued command once the takeover delay has passed")
  func takeover() async throws {
    let delay: Int64 = 300
    let command = try #require(ReplyDistributionTests.commandIDs(perMember: 1)["a"]?.first)
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Recovered"))])
    let chat = try await rig.chat("c1")
    try await chat.send(command: command, message: "m1", text: "hi")
    let dead = try await Self.abandon(command, instance: "a", leaseAt: 1, in: rig)
    try await WorkerRecovery.recover(instance: nil, expiry: 5_000, now: Chat.now(), on: rig.harness.server)
    let queued = try #require(try await rig.harness.find(CommandRecord.Key(owner: Self.owner, command: command)))

    // The command hashes to "a", which is gone; only "b" runs.
    try await withWorkers([rig.worker("b", members: ["a", "b"], takeoverDelay: delay)]) {
      try await Eventually.until("instance b to answer the requeued command") {
        try await chat.replies().contains { $0.state == .sent }
      }
    }

    let record = try #require(try await rig.harness.find(CommandRecord.Key(owner: Self.owner, command: command)))
    #expect(record.state == .completed)
    #expect(record.instance == "b")
    let replies = try await chat.replies()
    #expect(replies.map(\.state) == [.failed, .sent])
    #expect(replies.map(\.text) == ["Partial", "Recovered"])
    #expect(replies.first?.message == dead.reply)
    let taken = try #require(replies.last)
    #expect(taken.created - queued.created >= delay, "the command was taken before the takeover delay")
    let conversation = try #require(try await rig.harness.find(dead.conversationKey))
    #expect(conversation.runState == .idle)
    await rig.harness.close()
  }

  @Test("an instance that starts again requeues what it left running and answers it")
  func restart() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Recovered"))])
    let chat = try await rig.chat("c1")
    try await chat.send(command: "k1", message: "m1", text: "hi")
    // A fresh lease: only the instance id says this belongs to a crashed run.
    _ = try await Self.abandon("k1", instance: "a", leaseAt: Chat.now(), in: rig)

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await Eventually.until("the restarted instance to answer") {
        try await chat.replies().contains { $0.state == .sent }
      }
    }

    let replies = try await chat.replies()
    #expect(replies.map(\.state) == [.failed, .sent])
    let command = try #require(try await rig.harness.find(CommandRecord.Key(owner: Self.owner, command: "k1")))
    #expect(command.state == .completed)
    await rig.harness.close()
  }
}
