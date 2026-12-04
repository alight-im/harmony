/// How much one request to a custom endpoint's model may hold, and how much
/// of Harmony's prompt and tools go to it (docs/apps Data, Custom
/// endpoints).
public enum EndpointContext {
  /// The size assumed when neither the person nor the endpoint names one:
  /// the smallest default among common local servers. A smaller guess would
  /// waste a larger model, a larger one would have every reply refused.
  public static let assumed = 4_096

  /// The smallest model whose replies get the whole prompt and every tool.
  /// Below it they take the short form: brief instructions, no tools and only
  /// the newest turns.
  public static let smallestWholePrompt = 32_768

  /// The smallest model the light version works on. Below it even the brief
  /// instructions, a few tools and a person's memory leave too little for the
  /// conversation.
  public static let smallestLight = 16_384

  /// The largest window every request is fitted to. Harmony's whole prompt
  /// and tools are about 12,000 tokens before the person has said much: up to
  /// this size compacting early would leave little of the conversation.
  public static let largestFitted = 65_536

  /// How full a fitted window may get, in hundredths, before its history
  /// compacts.
  public static let fittedCompaction = 95

  /// The sizes a person may set.
  public static let settable: ClosedRange<Int64> = 512...10_000_000

  /// The kind of the failure a request refused as too long for its model
  /// carries (`ServiceFailure.kind`).
  public static let overflowKind = "context_overflow"

  /// How much of Harmony's prompt and tools a reply takes.
  public enum Form: Sendable, Equatable {
    case short
    case light
    case whole
  }

  /// The form for a model of `tokens`. `light` is the person's choice of the
  /// light version for the model; `needsTools` is a reply that cannot work
  /// without the whole prompt's tools, which ignores the choice.
  public static func form(for tokens: Int, light: Bool, needsTools: Bool) -> Form {
    if light, !needsTools, tokens >= smallestLight { return .light }
    return tokens < smallestWholePrompt ? .short : .whole
  }

  /// The size of `model` on `endpoint`: what the person set for that model,
  /// else what they set for the endpoint, else what the endpoint's model list
  /// gave, else ``assumed``.
  public static func tokens(of model: String, on endpoint: ModelEndpointRecord) -> Int {
    Int(
      endpoint.setContexts?.first { $0.model == model }?.tokens
        ?? endpoint.contextSize
        ?? endpoint.modelContexts?.first { $0.model == model }?.tokens
        ?? Int64(assumed))
  }

  /// The size `model` has when the person set none for it alone.
  public static func inheritedTokens(of model: String, on endpoint: ModelEndpoint) -> Int {
    Int(endpoint.contextSize ?? endpoint.modelContexts?.first { $0.model == model }?.tokens ?? Int64(assumed))
  }
}
