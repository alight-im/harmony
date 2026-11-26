import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

/// A model chosen on one device is the account's, like a message: it reaches
/// the server at once and is there after a relaunch.
@MainActor
@Suite("Model choice sync")
struct ModelChoiceSyncTests {
  @Test("a model chosen in a conversation is saved on the conversation, in V2 spelling", .timeLimit(.minutes(1)))
  func conversationChoiceSyncs() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.server.change { run in
      try await HarmonyRows(run).save(ConversationRecord(
        owner: ClientHarness.account, conversation: "c1", title: "c1", created: ClientHarness.at, updated: ClientHarness.at))
    }
    let opened = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await opened.run() }]) {
      try await until { opened.conversation != nil }
      // As V1 stored it: the gateway's route to the ChatGPT subscription.
      opened.choose(ModelRoute(provider: "gateway", model: "codex:gpt-6-luna"), thinking: "max")
      try await until { opened.conversation?.modelRoute == ModelRoute(provider: "openAI", model: "gpt-6-luna") }
    }
    let stored = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: ClientHarness.account, conversation: "c1"))
    }
    #expect(stored?.modelRoute == ModelRoute(provider: "openAI", model: "gpt-6-luna"))
    #expect(stored?.thinking == "max")
  }

  @Test("a model chosen on another device shows once this device's own choice has landed", .timeLimit(.minutes(1)))
  func otherDeviceChoiceShows() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.server.change { run in
      try await HarmonyRows(run).save(ConversationRecord(
        owner: ClientHarness.account, conversation: "c1", title: "c1", created: ClientHarness.at, updated: ClientHarness.at))
    }
    let opened = ConversationModel(id: "c1", connection: harness.connection)
    try await harness.running(alongside: [{ await opened.run() }]) {
      try await until { opened.conversation != nil }
      opened.choose(ModelRoute(provider: "anthropic", model: "claude-opus-5-5"), thinking: "high")
      try await until { opened.modelRoute == nil && opened.conversation?.modelRoute?.model == "claude-opus-5-5" }
      // Another device picks GPT 6 Luna.
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        var record = try #require(try await rows.find(ConversationRecord.Key(owner: ClientHarness.account, conversation: "c1")))
        record.modelRoute = ModelRoute(provider: "openAI", model: "gpt-6-luna")
        record.thinking = "max"
        try await rows.save(record)
      }
      try await until { opened.conversation?.modelRoute?.model == "gpt-6-luna" }
      #expect(opened.modelRoute == nil)
      #expect(opened.thinking == nil)
    }
  }

  @Test("a home model chosen before the preferences sync is saved once they do", .timeLimit(.minutes(1)))
  func earlyHomeChoiceIsKept() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let preferences = PreferencesModel(connection: harness.connection)
    try await harness.running(alongside: [{ await preferences.run() }]) {
      // Chosen at launch, before the first result arrives.
      await preferences.setHome(ModelRoute(provider: "openAI", model: "gpt-6-luna"), thinking: "max")
      try await until { preferences.homeModel == ModelRoute(provider: "openAI", model: "gpt-6-luna") }
    }
    let stored = try await harness.server.change { run in
      try await HarmonyRows(run).find(PreferencesRecord.Key(owner: ClientHarness.account))
    }
    #expect(stored?.homeModel == ModelRoute(provider: "openAI", model: "gpt-6-luna"))
  }
}
