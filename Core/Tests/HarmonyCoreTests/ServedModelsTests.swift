import HarmonyCore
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
}
