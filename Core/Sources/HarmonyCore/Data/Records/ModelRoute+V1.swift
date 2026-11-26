extension ModelRoute {
  /// V1 provider names and the AI SDK `Service` raw values they became.
  ///
  /// V1's gateway named providers in lower case; `codex` was its ChatGPT
  /// subscription route to OpenAI's models.
  static let v1Providers = [
    "anthropic": "anthropic",
    "codex": "openAI",
    "openai": "openAI",
    "openrouter": "openRouter",
  ]

  /// This route as V2 spells it: a `Service` raw value and that service's
  /// model id.
  ///
  /// V1 sent every model through its gateway, stored as provider `gateway`
  /// with the model `<gateway provider>:<id>`, or a bare id the gateway routed
  /// by name (`claude…` to Anthropic, `gpt-…` and `o…` to OpenAI). V1 also
  /// spelled providers in lower case. Imported conversations, favorites and
  /// default models keep those forms; this reads them. A route already in V2
  /// form, or one naming a provider V2 has no service for, comes back as is.
  public var v2: ModelRoute {
    var provider = provider
    var model = model
    if provider == "gateway" {
      let parts = model.split(separator: ":", maxSplits: 1).map(String.init)
      if parts.count == 2, Self.v1Providers[parts[0]] != nil {
        (provider, model) = (parts[0], parts[1])
      } else if let routed = Self.v1Provider(routing: model) {
        provider = routed
      } else {
        return self
      }
    }
    guard let service = Self.v1Providers[provider] else { return ModelRoute(provider: provider, model: model) }
    return ModelRoute(provider: service, model: model)
  }

  /// The provider V1's gateway sent a bare model id to, by its name.
  private static func v1Provider(routing model: String) -> String? {
    let id = model.lowercased()
    if id.hasPrefix("claude") { return "anthropic" }
    if id.hasPrefix("gpt-") || id.hasPrefix("codex") || id.hasPrefix("o1") || id.hasPrefix("o3") || id.hasPrefix("o4") {
      return "openai"
    }
    return nil
  }
}
