import HarmonyCore
import Testing

/// Routes imported from V1 read as V2 routes.
@Suite("V1 model routes")
struct ModelRouteV1Tests {
  @Test("a gateway route with a provider prefix names that provider's service")
  func prefixed() {
    #expect(ModelRoute(provider: "gateway", model: "anthropic:claude-opus-5-5").v2 == ModelRoute(provider: "anthropic", model: "claude-opus-5-5"))
    #expect(ModelRoute(provider: "gateway", model: "codex:gpt-6-sol").v2 == ModelRoute(provider: "openAI", model: "gpt-6-sol"))
    #expect(ModelRoute(provider: "gateway", model: "openrouter:x/y").v2 == ModelRoute(provider: "openRouter", model: "x/y"))
  }

  @Test("a bare gateway id is routed by its name, as V1 did")
  func bare() {
    #expect(ModelRoute(provider: "gateway", model: "claude-sonnet-5-5").v2 == ModelRoute(provider: "anthropic", model: "claude-sonnet-5-5"))
    #expect(ModelRoute(provider: "gateway", model: "gpt-5.5").v2 == ModelRoute(provider: "openAI", model: "gpt-5.5"))
  }

  @Test("V2 routes and providers V2 has no service for are kept")
  func kept() {
    #expect(ModelRoute(provider: "anthropic", model: "claude-opus-5-5").v2 == ModelRoute(provider: "anthropic", model: "claude-opus-5-5"))
    #expect(ModelRoute(provider: "openAI", model: "gpt-6-sol").v2 == ModelRoute(provider: "openAI", model: "gpt-6-sol"))
    #expect(ModelRoute(provider: "gateway", model: "groq:llama").v2 == ModelRoute(provider: "gateway", model: "groq:llama"))
    #expect(ModelRoute(provider: "openai", model: "gpt-5").v2 == ModelRoute(provider: "openAI", model: "gpt-5"))
  }
}
