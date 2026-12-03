import Foundation
import HarmonyCore
@testable import HarmonyWorker
import KwiftDB
import Testing

/// While a model's prompt cache is warm, its replies keep the memory the
/// cache was written with and are told each change with a turn, once; a Work
/// conversation's memory is Work memory (docs/DATA.md, Memory in prompts,
/// Work memory).
@Suite("Memory in prompts")
struct MemoryPinningTests {
  @Test("while the cache is warm, each memory change reaches a conversation once, never the one that caused it, and an expired cache writes the memory into the instructions")
  func pinned() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Okay.", inputTokens: 3, outputTokens: 1))])
    try await write(document: "PROFILE-A", base: 0, change: "- FACT-A", from: nil, on: rig)
    let chat = try await rig.chat("c1")

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      var parent: String?
      for (index, step) in ["one", "two", "three", "four"].enumerated() {
        // Another conversation's fact, then one this conversation caused.
        if index == 1 { try await write(document: "PROFILE-B", base: 1, change: "- FACT-B", from: "other", on: rig) }
        if index == 2 { try await write(document: "PROFILE-C", base: 2, change: "- FACT-C", from: "c1", on: rig) }
        if index == 3 { try await expirePins(on: rig) }
        try await chat.send(command: "k\(index)", message: "m\(index)", parent: parent, text: step)
        try await Eventually.until("reply \(index + 1) to be sent") {
          let replies = try await chat.replies()
          return replies.count == index + 1 && replies.allSatisfy { $0.state == .sent }
        }
        parent = try await chat.replies().last?.message
      }
    }

    let bodies = await rig.provider.bodies
    try #require(bodies.count == 4)
    // The first reply writes A into the instructions and tells no change.
    #expect(bodies[0].contains("MEMORY PROFILE-A"))
    #expect(!bodies[0].contains("UPDATE"))
    // B arrives while A's cache is warm: A stays, B's change alone comes
    // with the turn, never the whole memory.
    #expect(bodies[1].contains("MEMORY PROFILE-A"))
    #expect(occurrences("FACT-B", in: bodies[1]) == 1)
    #expect(!bodies[1].contains("REPLACE"))
    // The next turn keeps that update where it was; C came from this
    // conversation, so it is not told.
    #expect(bodies[2].contains("MEMORY PROFILE-A"))
    #expect(occurrences("FACT-B", in: bodies[2]) == 1)
    #expect(!bodies[2].contains("FACT-C"))
    // Once the cache has expired, C is written into the instructions and
    // nothing more is told.
    #expect(bodies[3].contains("MEMORY PROFILE-C"))
    #expect(!bodies[3].contains("MEMORY PROFILE-A"))
    #expect(occurrences("UPDATE", in: bodies[3]) == 1)
    await rig.harness.close()
  }

  @Test("a Work conversation's instructions hold the work profile and never the main profile")
  func workMemory() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Okay.", inputTokens: 3, outputTokens: 1))])
    let record = MemoryDocumentRecord(
      owner: Chat.owner, document: "MAIN-PROFILE", version: 1, updated: Chat.now(), work: "WORK-NOTE", workVersion: 1)
    try await rig.harness.server.change { run in try await HarmonyRows(run).save(record) }
    let work = try await rig.chat("work")

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await work.send(command: "w0", message: "wm0", text: "Build it", kind: .work)
      try await Eventually.until("the Work reply to be sent") {
        let replies = try await work.replies()
        return replies.count == 1 && replies.allSatisfy { $0.state == .sent }
      }
    }

    let bodies = await rig.provider.bodies
    try #require(bodies.count == 1)
    #expect(bodies[0].contains("WORK MEMORY WORK-NOTE"))
    #expect(!bodies[0].contains("MAIN-PROFILE"))
    await rig.harness.close()
  }

  @Test("changed instructions come whole with the turn while the cache is warm, and new tools are offered at once")
  func instructionsPinned() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Okay.", inputTokens: 3, outputTokens: 1))])
    let chat = try await rig.chat("c1")
    // The previous deploy's prefix, still warm: its instructions in the
    // account's personality (friendly when unset) and its tools, with the
    // memory entries it holds counted (a pin without them is used as if it
    // had expired).
    let before = try WorkerRig.agent(
      provider: rig.provider, server: rig.harness.server, database: rig.harness.database, base: "BASE-ONE")
    let previous = PromptCacheRecord(
      owner: Chat.owner, model: PromptCachePins.name(of: WorkerRig.model),
      instructions: try before.instructions(section: Personality.standard.promptSection, memory: nil),
      profile: "", pages: "", tools: ["read_memory_page", "search_memories"],
      expires: Chat.now() + 3_600_000, updated: Chat.now(), memoryEntries: 0)
    try await rig.harness.server.change { run in try await HarmonyRows(run).save(previous) }

    // This deploy changed the instructions and added a tool.
    let open = Latch()
    open.open()
    let after = try WorkerRig.agent(
      provider: rig.provider, server: rig.harness.server, database: rig.harness.database,
      tools: [AgentTool.echo(waitingAt: open)], base: "BASE-TWO")
    let worker = WorkerRig.worker("a", server: rig.harness.server, database: rig.harness.database, agent: after, members: { ["a"] })

    try await withWorkers([worker]) {
      var parent: String?
      for index in 0..<2 {
        if index == 1 { try await expirePins(on: rig) }
        try await chat.send(command: "k\(index)", message: "m\(index)", parent: parent, text: "turn \(index)")
        try await Eventually.until("reply \(index + 1) to be sent") {
          let replies = try await chat.replies()
          return replies.count == index + 1 && replies.allSatisfy { $0.state == .sent }
        }
        parent = try await chat.replies().last?.message
      }
    }

    let bodies = await rig.provider.bodies
    try #require(bodies.count == 2)
    // While the cache is warm, the old instructions stay and the new ones
    // come with the turn. The tools differ from the pin's, so a deploy
    // changed them: the reply offers the new tool at once and the pin takes
    // it, instead of hiding it for as long as the pin stays warm.
    #expect(bodies[0].contains("BASE-ONE"))
    #expect(occurrences("NEW INSTRUCTIONS FRIENDLY BASE-TWO", in: bodies[0]) == 1)
    #expect(bodies[0].contains("\"echo\""))
    // Once it expired, the current prefix is sent.
    #expect(!bodies[1].contains("BASE-ONE"))
    #expect(bodies[1].contains("\"echo\""))
    await rig.harness.close()
  }

  @Test("Work has its tunnel tools immediately even while Chat's model cache is warm")
  func workToolsHaveSeparatePin() async throws {
    let rig = try await WorkerRig(responses: [
      .stream(AnthropicWire.answer("I can use the computer.", inputTokens: 3, outputTokens: 1)),
    ])
    let work = try await rig.chat("work")
    try await rig.harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(
        WorkFolderRecord(owner: Chat.owner, folder: "mac-work", path: "/Users/ada/Work", device: "mac"))
      try await rows.save(PromptCacheRecord(
        owner: Chat.owner, model: PromptCachePins.name(of: WorkerRig.model), instructions: "OLD CHAT PREFIX",
        profile: "", pages: "", tools: ["read_memory_page", "search_memories"],
        expires: Chat.now() + 3_600_000, updated: Chat.now(), memoryEntries: 0))
    }

    try await withWorkers([rig.worker("a", members: ["a"])]) {
      try await work.send(
        command: "work-command", message: "work-message", text: "Inspect this project",
        kind: .work, folder: "/Users/ada/Work")
      try await Eventually.until("Work reply to start", deadline: .seconds(3)) {
        try await work.replies().count == 1
      }
      // A failed reply is not kept: its failure is the conversation's.
      let key = ConversationRecord.Key(owner: Chat.owner, conversation: "work")
      try await Eventually.until("Work reply to finish") {
        let replies = try await work.replies()
        let failure = try await rig.harness.find(key)?.failure
        return failure != nil || (replies.count == 1 && replies[0].state != .streaming)
      }
      let failure = try await rig.harness.find(key)?.failure
      #expect(failure == nil, "Work reply failure: \(failure ?? "")")
      let reply = try #require(await work.replies().first)
      #expect(reply.state == .sent)
    }

    let bodies = await rig.provider.bodies
    try #require(bodies.count == 1)
    let request = try #require(JSONSerialization.jsonObject(with: Data(bodies[0].utf8)) as? [String: Any])
    let tools = try #require(request["tools"] as? [[String: Any]])
    let offered = Set(tools.compactMap { $0["name"] as? String })
    for tool in ["run_script", "patch_and_run_script"] {
      #expect(offered.contains(tool), "Work request should include \(tool)")
    }
    let pins = try await WorkerReads.read(rig.harness.database) { rows in
      try await rows.all(PromptCacheRecord.self, where: [.equals("owner", Chat.owner)])
    }
    #expect(pins.contains { $0.model == PromptCachePins.name(of: WorkerRig.model) })
    #expect(pins.contains { $0.model == PromptCachePins.name(of: WorkerRig.model, scope: .work) })
    await rig.harness.close()
  }

  /// Writes the profile as the librarian does, with one history entry
  /// listing `change` and caused by the conversation `from`. The document
  /// is long, so a change is always shorter than the whole memory.
  private func write(document: String, base: Int64, change: String, from conversation: String?, on rig: WorkerRig) async throws {
    let write = MemoryDocumentWrite(
      owner: Chat.owner, document: document + " " + String(repeating: "padding ", count: 40), base: base,
      voice: .standard,
      history: [MemoryHistoryNote(detail: "Folded 1 new fact into the profile.", changes: change, conversation: conversation)],
      at: Chat.now())
    let wrote = try await rig.harness.server.change { run in try await MemoryWorkerMutations.writeDocument(HarmonyRows(run), write) }
    #expect(wrote)
  }

  private func expirePins(on rig: WorkerRig) async throws {
    try await rig.harness.server.change { run in
      let rows = HarmonyRows(run)
      for var pin in try await rows.all(PromptCacheRecord.self, where: [.equals("owner", Chat.owner)]) {
        pin.expires = 0
        try await rows.save(pin)
      }
    }
  }

  private func occurrences(_ text: String, in body: String) -> Int {
    body.components(separatedBy: text).count - 1
  }
}
