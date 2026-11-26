/// A provider whose subscription or API credential an account can link
/// (docs/DATA.md, Model logins).
public enum ModelLoginProvider: String, Codable, CaseIterable, Sendable, Identifiable {
  /// A Claude subscription.
  case claude
  /// A ChatGPT plan, through Sign in with ChatGPT.
  case openai
  /// An NVIDIA API Catalog key for hosted NIM models.
  case nvidiaNIM
  /// An OpenRouter API key.
  case openRouter

  public var id: String { rawValue }

  /// The name apps show.
  public var title: String {
    switch self {
    case .claude: "Claude"
    case .openai: "OpenAI"
    case .nvidiaNIM: "NVIDIA NIM"
    case .openRouter: "OpenRouter"
    }
  }

  /// Whether the login is an API key the person pastes, rather than an
  /// account sign-in with tokens to refresh.
  public var usesAPIKey: Bool { self == .nvidiaNIM || self == .openRouter }

  /// Whether a conversation stays on the login it started on when the
  /// account has not said (`preferences.loginAffinity` is nil).
  public var keepsConversationsByDefault: Bool { self == .openai }

  /// The catalog service whose models use this login: Anthropic uses Claude,
  /// `openAI` uses OpenAI, and `nvidiaNIM` uses an NVIDIA key. Other services
  /// use the server's own credentials.
  public init?(catalogProvider: String) {
    switch catalogProvider {
    case "anthropic": self = .claude
    case "openAI": self = .openai
    case "nvidiaNIM": self = .nvidiaNIM
    case "openRouter": self = .openRouter
    default: return nil
    }
  }
}
