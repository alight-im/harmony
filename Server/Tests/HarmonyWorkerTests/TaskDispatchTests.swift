import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

@Suite("Agent Bot dispatch")
struct TaskDispatchTests {
  @Test func aTimerQueuesOneRealTurnAndNeverRunsAsAPlugin() async throws {
    let harness = try await SyncHarness()
    let owner = "personal", bot = "digest"
    let thread = BotRecord.conversationID(for: bot)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(BotRecord(owner: owner, bot: bot, kind: .agent, name: "Digest",
        instructions: "Read the news", created: 1, updated: 1))
      try await rows.save(ConversationRecord(owner: owner, conversation: thread, title: "Digest",
        kind: .work, created: 1, updated: 1))
      try await rows.save(TimerRecord(owner: owner, timer: thread, target: .bot,
        schedule: .every(5, from: 100), nextRun: 100, createdBy: bot, created: 1, updated: 1))
    }
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      let due = TimerFire(owner: owner, timer: thread, at: 110)
      #expect(try await rows.dueTimers(at: 99).isEmpty)
      #expect(try await rows.dueTimers(at: 100).first?.timer == thread)
      #expect(try await SchedulerWorkerMutations.fire(rows, due) == .fired)
      #expect(try await SchedulerWorkerMutations.fire(rows, due) == .notDue)
      let later = TimerFire(owner: owner, timer: thread, at: 300_100)
      #expect(try await SchedulerWorkerMutations.fire(rows, later) == .skipped)
      let commands = try await rows.all(CommandRecord.self)
      #expect(commands.count == 1)
      #expect(commands.first?.kind == .reply && commands.first?.conversation == thread)
      #expect(try await rows.all(MessageRecord.self).first?.text == "Read the news")
      #expect(try await rows.all(BotWakeRecord.self).isEmpty)
      #expect(try await rows.all(ScheduledRunRecord.self).isEmpty)
    }
    await harness.close()
  }

  @Test func delegationContinuesOnlyTheActiveChatAndRetriesAreIdempotent() async throws {
    let harness = try await SyncHarness()
    let task = BotSave(bot: "day", kind: .agent, name: "Prepare", instructions: "Plan the day", at: 2)
    let request = Delegation(owner: "work", reply: "reply", launch: BotLaunch(task, command: "start"))
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(BotRecord(owner: "work", bot: BotRecord.chatID, kind: .chat,
        name: "Assistant", instructions: "", created: 1, updated: 1))
      try await rows.save(ConversationRecord(owner: "work", conversation: BotRecord.chatConversationID, title: "Assistant",
        runState: .running, activeLeaf: "reply", created: 1, updated: 1))
      let started = try await Delegation.commit(rows, request)
      #expect(try await Delegation.commit(rows, request) == started)
      #expect(try await rows.all(CommandRecord.self).count == 1)
      let foreign = Delegation(owner: "personal", reply: request.reply, launch: request.launch)
      await #expect(throws: FunctionFailure.self) { try await Delegation.commit(rows, foreign) }
      #expect(try await rows.find(BotRecord.Key(owner: "personal", bot: started)) == nil)
    }
    await harness.close()
  }
}
