/// Arguments of `harmony-model-login-key`: an API key to link, for NVIDIA NIM
/// or OpenRouter (docs/DATA.md, Model logins).
public struct ModelLoginKey: Codable, Sendable, Equatable {
  /// The provider the key is for: `nvidiaNIM` or `openRouter`.
  public var provider: ModelLoginProvider
  public var apiKey: String
  /// A human-readable label; the secret itself is never returned by queries.
  public var label: String
  public var at: Int64
  /// The computer the key is for, which holds it; nil when the app names none.
  public var device: String?

  public init(provider: ModelLoginProvider, apiKey: String, label: String, at: Int64, device: String? = nil) {
    self.device = device
    self.provider = provider
    self.apiKey = apiKey
    self.label = label
    self.at = at
  }
}
