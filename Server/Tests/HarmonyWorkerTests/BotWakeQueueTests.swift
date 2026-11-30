import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

@Suite("Agent Bot wake queue")
struct BotWakeQueueTests {
  @Test func retryPreservesFirstEnqueueAndOwnersAreIndependent() async throws {
    let harness = try await SyncHarness()
    for owner in ["ada", "bea"] {
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        try await rows.save(BotRecord(owner: owner, bot: "agent", kind: .agent, name: "Agent",
                                      instructions: "", created: 1, updated: 1))
        let result = try await BotWakeQueue.enqueue(rows, owner: owner, bot: "agent", timer: "t", due: 10, at: 20)
        #expect(result == .enqueued)
      }
    }
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      let retry = try await BotWakeQueue.enqueue(rows, owner: "ada", bot: "agent", timer: "t", due: 10, at: 30)
      #expect(retry == .alreadyQueued)
      let next = try await BotWakeQueue.enqueue(rows, owner: "ada", bot: "agent", timer: "t", due: 40, at: 41)
      #expect(next == .enqueued)
      #expect(try await rows.all(BotWakeRecord.self, where: []).count == 3)
      #expect(try await rows.all(ScheduledRunRecord.self, where: []).isEmpty)
    }
    for owner in ["ada", "bea"] {
      let row = try await harness.find(BotWakeRecord.Key(owner: owner, bot: "agent", timer: "t", due: 10))
      #expect(row?.created == 20)
    }
  }

  @Test func onlyEnabledAgentBotsOfTheOwnerAreEligible() async throws {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for bot in [
        BotRecord(owner: "bea", bot: "foreign", kind: .agent, name: "Foreign", instructions: "", created: 1, updated: 1),
        BotRecord(owner: "ada", bot: "chat", kind: .chat, name: "Chat", instructions: "", created: 1, updated: 1),
        BotRecord(owner: "ada", bot: "off", kind: .agent, name: "Off", instructions: "", enabled: false, created: 1, updated: 1),
      ] { try await rows.save(bot) }
      for bot in ["foreign", "chat", "off", "missing"] {
        let result = try await BotWakeQueue.enqueue(rows, owner: "ada", bot: bot, timer: "t", due: 10, at: 20)
        #expect(result == .unavailable)
      }
      #expect(try await rows.all(BotWakeRecord.self, where: []).isEmpty)
    }
  }
}
