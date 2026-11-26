import AI
import AIOpenAI
import Foundation
import HarmonyCore
import ModelBoard

/// The mock model (docs/DATA.md, Mock model): served when the server's
/// `HARMONY_MOCK_MODELS` is set, answered by the AI SDK's
/// `MockModelTransport`, never a real model.
enum MockModels {
  /// The model's id under the `custom` service.
  static let id = "mock"

  /// Whether the server serves the mock model.
  static func isEnabled(in environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
    guard let value = environment["HARMONY_MOCK_MODELS"] else { return false }
    return !value.isEmpty && value != "0"
  }

  /// The backend mock requests go through: OpenAI chat completions to the
  /// mock host.
  static var backend: OpenAIBackend {
    OpenAIBackend(apiKey: "mock", baseURL: MockModelTransport.baseURL, endpoint: .chatCompletions, service: .custom)
  }

  /// The model replies resolve to.
  static var model: ModelBoard.Model {
    ModelBoard.Model(
      displayName: "Mock",
      identity: ModelIdentity(provider: .custom, family: .custom, version: "1"),
      capabilities: ModelCapabilities(streaming: true, toolCalling: true, reasoning: true),
      remoteIDs: [RemoteModelID(service: .custom, protocol: .openAI, region: .global, id: id)])
  }

  /// The catalog's `custom` provider, listing the mock model.
  static var provider: ProviderRecord {
    ProviderRecord(
      provider: Service.custom.rawValue, name: "Mock", available: true,
      models: [CatalogModel(model: id, displayName: "Mock", namespace: "Mock", reasoningEfforts: [])])
  }
}
