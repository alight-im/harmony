@testable import HarmonyCore
import ModelBoard
import Testing

/// Which catalog models a login serves from its provider's list (docs/DATA.md,
/// Model logins, served models).
@Suite("Served models")
struct ServedModelsTests {
  private let glm5 = Providers.ZAI.glm5

  @Test("a raw id is family-version, then -variant, lowercase")
  func rawID() {
    #expect(ServedModels.rawID(of: glm5) == "glm-5")
    #expect(ServedModels.rawID(of: Providers.OpenAI.GPT.V6_1.sol) == "gpt-6.1-sol")
  }

  @Test("a remote id for the service is used when listed, and only then")
  func remoteID() {
    let sol = Providers.OpenAI.GPT.V6_1.sol
    #expect(ServedModels.id(of: sol, on: .openAI, served: nil) == "gpt-6.1-sol")
    #expect(ServedModels.id(of: sol, on: .openAI, served: ["gpt-6.1-sol"]) == "gpt-6.1-sol")
    #expect(ServedModels.id(of: sol, on: .openAI, served: ["gpt-6-luna"]) == nil)
  }

  @Test("without a remote id for the service, the raw id matches a listed id past its vendor prefix")
  func rawIDMatch() {
    #expect(ServedModels.id(of: glm5, on: .nvidiaNIM, served: ["z-ai/glm-5", "z-ai/glm-5.3-flash"]) == "z-ai/glm-5")
    #expect(ServedModels.id(of: glm5, on: .nvidiaNIM, served: ["z-ai/glm-5.3-flash"]) == nil)
    #expect(ServedModels.id(of: glm5, on: .nvidiaNIM, served: nil) == nil)
  }

  @Test("a model the server publishes shows although this program's catalog has never heard of it")
  func publishedModelNewerThanTheCatalog() {
    let provider = ProviderRecord(
      provider: "anthropic", name: "anthropic", available: true,
      models: [
        CatalogModel(model: "claude-opus-99", displayName: "Claude Opus 99", reasoningEfforts: ["low"]),
        CatalogModel(model: "claude-opus-5-5", displayName: "Claude Opus 5.5", reasoningEfforts: ["low"]),
        CatalogModel(model: "claude-opus-98", displayName: "Claude Opus 98", reasoningEfforts: ["low"]),
      ])
    let shown = AccountModels.models(
      of: provider, on: .anthropic, logins: [login(.claude, served: ["claude-opus-5-5", "claude-opus-99"])])
    #expect(shown.map(\.model) == ["claude-opus-99", "claude-opus-5-5"])
  }

  @Test("a model known without an id for the provider is added once, under the id the login lists")
  func rawIDModelIsAdded() {
    let flash = CatalogModel(model: "z-ai/glm-5.3-flash", displayName: "GLM-5.3 Flash", reasoningEfforts: [])
    let provider = ProviderRecord(provider: "nvidiaNIM", name: "NVIDIA NIM", available: true, models: [flash])
    let shown = AccountModels.models(
      of: provider, on: .nvidiaNIM, logins: [login(.nvidiaNIM, served: ["z-ai/glm-5", "z-ai/glm-5.3-flash"])])
    #expect(shown.map(\.model) == ["z-ai/glm-5.3-flash", "z-ai/glm-5"])
  }

  private func login(_ provider: ModelLoginProvider, served: [String]?) -> ModelLoginRecord {
    ModelLoginRecord(
      owner: "someone", login: "l1", provider: provider, email: "a@example.com", order: 0,
      access: "a", refresh: "r", expires: 0, served: served, created: 0, updated: 0)
  }
}
