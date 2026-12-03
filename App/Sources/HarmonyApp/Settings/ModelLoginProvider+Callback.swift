import HarmonyCore

extension ModelLoginProvider {
  /// The loopback port the provider's sign-in comes back to: Claude Code's
  /// client only allows `localhost:54545`; OpenAI's takes any free port.
  var callbackPort: UInt16? {
    switch self {
    case .claude: 54545
    case .openai, .nvidiaNIM, .openRouter, .devin: nil
    }
  }

  /// The path the provider's sign-in comes back to.
  var callbackPath: String {
    switch self {
    case .claude: "/callback"
    case .openai, .nvidiaNIM, .openRouter, .devin: "/auth/callback"
    }
  }
}
