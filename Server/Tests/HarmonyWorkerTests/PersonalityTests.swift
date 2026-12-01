import Foundation
import HarmonyCore
@testable import HarmonyWorker
import KwiftDB
import Testing

/// The account's personality chooses the reply charter and the voice memory
/// is written in (docs/DATA.md, Personality).
@Suite("Personality")
struct PersonalityTests {
  @Test("a reply uses the friendly charter when the preference is unset")
  func defaultFriendly() async throws {
    let body = try await replyBody(personality: nil)
    #expect(body.contains("FRIENDLY"))
    #expect(!body.contains("PROFESSIONAL"))
  }

  @Test("a reply uses the account's chosen charter")
  func chosenProfessional() async throws {
    let body = try await replyBody(personality: .professional)
    #expect(body.contains("PROFESSIONAL"))
    #expect(!body.contains("FRIENDLY"))
  }

  @Test("a memory document write stamps the personality it was written in")
  func documentWriteStampsVoice() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Unused"))])
    let wrote = try await rig.harness.server.change { run in
      try await MemoryWorkerMutations.writeDocument(
        HarmonyRows(run),
        MemoryDocumentWrite(
          owner: Chat.owner, document: "A warm profile", base: 0, voice: .enthusiastic,
          history: [MemoryHistoryNote(detail: "Rewritten in the enthusiastic voice.")], at: Chat.now()))
    }
    #expect(wrote)
    let stored = try #require(try await rig.harness.find(MemoryDocumentRecord.Key(owner: Chat.owner)))
    #expect(stored.voice == .enthusiastic)
    #expect(stored.version == 1)
    await rig.harness.close()
  }

  @Test("the librarian rewrites pre-personality memory in the standard voice")
  func librarianRevoicesLegacyMemory() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("WARM PROFILE"))])
    try await rig.harness.server.change { run in
      try await HarmonyRows(run).save(MemoryDocumentRecord(
        owner: Chat.owner, document: "COLD PROFILE", version: 3, updated: Chat.now()))
    }
    let librarian = try MemoryLibrarian(
      server: rig.harness.server,
      database: rig.harness.database,
      harness: rig.agent,
      prompts: AgentPromptLibrary.loadMemoryPrompts(),
      model: { _ in WorkerRig.model },
      now: { Chat.now() })

    try await withThrowingDiscardingTaskGroup { group in
      group.addTask { await librarian.run() }
      defer { group.cancelAll() }
      try await Eventually.until("memory to be revoiced", deadline: .seconds(3)) {
        let stored = try await rig.harness.find(MemoryDocumentRecord.Key(owner: Chat.owner))
        return stored?.voice == .friendly && stored?.document == "WARM PROFILE"
      }
    }

    let body = try #require(await rig.provider.bodies.first)
    #expect(body.contains("close friend who knows the person well"))
    #expect(body.contains("COLD PROFILE"))
    await rig.harness.close()
  }

  /// Runs one reply and returns the model request it made.
  private func replyBody(personality: Personality?) async throws -> String {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Okay.", inputTokens: 3, outputTokens: 1))])
    if let personality {
      try await rig.harness.server.change { run in
        try await HarmonyRows(run).save(PreferencesRecord(owner: Chat.owner, personality: personality, updated: Chat.now()))
      }
    }
    let chat = try await rig.chat("c-\(personality?.rawValue ?? "default")")
    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await chat.send(command: "k1", message: "m1", text: "hi")
      try await Eventually.until("the reply to be sent") {
        let replies = try await chat.replies()
        return replies.count == 1 && replies[0].state == .sent
      }
    }
    let body = try #require(await rig.provider.bodies.first)
    await rig.harness.close()
    return body
  }
}
