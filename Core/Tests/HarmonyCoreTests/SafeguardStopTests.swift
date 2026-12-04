import AI
@testable import HarmonyCore
import ModelBoard
import Testing

@Suite("Safeguard stops")
struct SafeguardStopTests {
  private let model = Model(
    identity: ModelIdentity(provider: .anthropic, family: .claude, version: "test"),
    capabilities: ModelCapabilities(streaming: true))

  @Test func aProviderStopInterruptsPartialTextAndNamesTheAnsweringModel() {
    var response = AI.Response(
      model: model, output: [.text(TextPart("An unfinished reply"))], finishReason: .refusal,
      providerMetadata: .object(["refusal": .object([
        "category": .string("general_harms"), "explanation": .string("  The provider declined.  "),
      ])]))
    let stop = AgentHarness.safeguardStop(in: response, model: "Answering model")
    #expect(stop == SafeguardStop(
      model: "Answering model", category: "general_harms", explanation: "The provider declined."))
    response.providerMetadata = .object(["refusal": .object([:])])
    #expect(AgentHarness.safeguardStop(in: response, model: "Model") == SafeguardStop(model: "Model"))
    response.finishReason = .completed
    #expect(AgentHarness.safeguardStop(in: response, model: "Model") == nil)
  }

  @Test func aModelWithoutACatalogNameUsesTheServedIDBeforeTheRequestedID() {
    var response = AI.Response(model: model, output: [], finishReason: .refusal, servedModel: "claude-served")
    response.model.remoteIDs = [
      RemoteModelID(service: .anthropic, protocol: .anthropic, region: .global, id: "claude-requested")
    ]
    #expect(AgentHarness.safeguardStop(in: response, model: "")?.model == "claude-served")
    response.servedModel = "  "
    #expect(AgentHarness.safeguardStop(in: response, model: "")?.model == "claude-requested")
    response.model.remoteIDs = []
    #expect(AgentHarness.safeguardStop(in: response, model: "")?.model == "Claude test")
  }

  @Test func aPlainTextRefusalStaysVisible() {
    var response = AI.Response(model: model, output: [.text(TextPart("I cannot answer."))], finishReason: .refusal)
    #expect(AgentHarness.safeguardStop(in: response, model: "Model") == nil)
    response.output = [.text(TextPart("  "))]
    #expect(AgentHarness.safeguardStop(in: response, model: "Model") == SafeguardStop(model: "Model"))
  }
}
