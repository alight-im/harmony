import HarmonyCore
import KwiftDB
@testable import HarmonyWorker
import Testing

/// The person asks for a conversation's title again (docs/DATA.md, Titles).
@Suite("Conversation retitle")
struct ConversationRetitleTests {
  @Test("a title command names the conversation again from its branch, over a rename, once")
  func retitleReplacesARename() async throws {
    let rig = try await WorkerRig(responses: [
      .stream(AnthropicWire.answer("Lifetimes tie borrows to scopes.")),
      .stream(AnthropicWire.answer("Rust Lifetimes")),
      .stream(AnthropicWire.answer("Borrowing in Rust")),
    ])
    let chat = try await rig.chat("c1")
    let key = ConversationRecord.Key(owner: Chat.owner, conversation: "c1")

    try await withWorkers([rig.worker("a", members: ["a"], titler: try rig.titler())]) {
      try await chat.send(command: "k1", message: "m1", text: "How do Rust lifetimes work?")
      try await Eventually.until("the first reply to name the conversation") {
        try await rig.harness.find(key)?.title == "Rust Lifetimes"
      }
      try await chat.rename(to: "Mine")
      try await chat.retitle(command: "t1")
      try await Eventually.until("the title command to name it again") {
        try await rig.harness.find(key)?.title == "Borrowing in Rust"
      }
      let command = try await rig.harness.server.change { run in
        try await HarmonyRows(run).find(CommandRecord.Key(owner: Chat.owner, command: "t1"))
      }
      #expect(command?.kind == .title)
      #expect(command?.state == .completed)
    }
    // Three model calls: the reply, its title, and the one asked for.
    #expect(await rig.provider.requests == 3)
    await rig.harness.close()
  }
}
