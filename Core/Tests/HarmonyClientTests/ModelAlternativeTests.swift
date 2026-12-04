import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

/// The model offered when another one's safeguards stopped a reply.
@MainActor
@Suite("Model offered instead of a stopped one")
struct ModelAlternativeTests {
  @Test("it is the newest older model of the same line that can be used", .timeLimit(.minutes(1)))
  func newestOlderOfTheLine() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(ProviderRecord(provider: "anthropic", name: "Anthropic", available: true, models: [
        CatalogModel(model: "claude-opus-5-6", displayName: "Opus 5.6"),
        CatalogModel(model: "claude-opus-4-8", displayName: "Opus 4.8"),
        CatalogModel(model: "claude-opus-5-5", displayName: "Opus 5.5"),
        CatalogModel(model: "claude-haiku-5-5", displayName: "Haiku 5.5"),
      ]))
      try await rows.save(ProviderRecord(provider: "openAI", name: "OpenAI", available: false, models: [
        CatalogModel(model: "gpt-6-luna", displayName: "GPT-6 Luna"),
        CatalogModel(model: "gpt-6.1-luna", displayName: "GPT-6.1 Luna"),
      ]))
    }
    let catalog = ModelCatalogModel(connection: harness.connection)
    let opus = ModelRoute(provider: "anthropic", model: "claude-opus-5-6")
    try await harness.running(alongside: [{ await catalog.run() }]) {
      try await until { catalog.providers.count == 2 }
      // Without a Claude login none of its models can answer.
      #expect(catalog.alternative(to: opus, stopped: "Opus 5.6") == nil)
      try await harness.server.change { run in
        try await HarmonyRows(run).save(
          ModelLoginRecord(
            owner: ClientHarness.account, login: "l1", provider: .claude, email: "a@example.com", order: 0,
            access: "a", refresh: "r", expires: 0, created: 0, updated: 0))
      }
      try await until { catalog.availableProviders.contains { $0.provider == "anthropic" } }
    }
    #expect(catalog.alternative(to: opus, stopped: "Opus 5.6")?.displayName == "Opus 5.5")
    // A model that already stood in and was stopped as well is not offered.
    #expect(catalog.alternative(to: opus, stopped: "Opus 5.5")?.displayName == "Opus 4.8")
    #expect(catalog.alternative(to: opus, stopped: "claude-opus-5-5")?.displayName == "Opus 4.8")
    #expect(catalog.alternative(to: ModelRoute(provider: "anthropic", model: "claude-haiku-5-5"), stopped: "Haiku 5.5") == nil)
    #expect(catalog.alternative(to: ModelRoute(provider: "openAI", model: "gpt-6.1-luna"), stopped: "GPT-6.1 Luna") == nil)
  }

  @Test("the reason names the model and the area, and leaves out one it does not know")
  func reason() {
    #expect(
      SafeguardStop(model: "Opus 5.6", category: "bio").reason
        == "Opus 5.6's safeguards stopped this reply because of what it says about biology.")
    #expect(SafeguardStop(model: "Opus 5.6", category: "new_area").reason == "Opus 5.6's safeguards stopped this reply.")
    #expect(SafeguardStop(model: "Opus 5.6", explanation: "  ").explanation == nil)
    #expect(!SafeguardStop(model: "Opus 5.6", category: "reasoning_extraction").allowsAnotherModel)
  }
}
