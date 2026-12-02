import AI
import AIOpenAI
import AIOpenRouter
import AISubscriptions
import AISubscriptionsInternal
import Foundation
import HarmonyCore
import KwiftDB
import ModelBoard

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The model gateway.
///
/// Claude and OpenAI models run on the logins each account linked
/// (docs/DATA.md, Model logins): their backends send unsigned requests, and
/// `transport` (a ``ModelLoginTransport``) signs each one with a login of the
/// account it is made for. The server holds no key of its own; NVIDIA NIM
/// and OpenRouter use each account's API keys the same way.
enum GatewayFactory {
  static func make(transport: any HTTPTransport) -> Gateway {
    var backends: [any AIBackend] = [
      ClaudeSubscriptionBackend(),
      OpenAIBackend(apiKey: ModelLoginTransport.openAIKey),
      OpenAIBackend(
        apiKey: ModelLoginTransport.nvidiaNIMKey,
        baseURL: "https://integrate.api.nvidia.com/v1",
        endpoint: .chatCompletions,
        service: .nvidiaNIM,
        dialect: OpenAIDialect(
          reasoningEffort: .nvidiaNIM,
          additionalFields: [
            "chat_template_kwargs": .object(["force_nonempty_content": .bool(true)])
          ])),
      // Signed with the account's OpenRouter key by ModelLoginTransport.
      OpenRouterBackend(apiKey: ModelLoginTransport.openRouterKey, title: "Harmony"),
      // Built with a placeholder session; ModelLoginTransport signs each
      // request with the account's Devin login (internal developers only).
      DevinBackend(session: DevinSession(token: DevinRequestSigning.placeholderToken)),
    ]
    if MockModels.isEnabled() { backends.append(MockModels.backend) }
    return Gateway(backends: backends, transport: transport)
  }

  /// The server's default model, from `HARMONY_DEFAULT_MODEL` as
  /// `service/model`.
  static func defaultRoute(from environment: [String: String] = ProcessInfo.processInfo.environment)
    -> ModelRoute?
  {
    guard let text = environment["HARMONY_DEFAULT_MODEL"] else { return nil }
    let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { return nil }
    return ModelRoute(provider: parts[0], model: parts[1])
  }
}
