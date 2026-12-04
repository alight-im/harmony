/// A secret harmonyd reads from ACS Secrets by a fixed name: a list of keys,
/// one per line, newest first (Harmony CLI spec, Server; the server's
/// `ServerSecret` table, which this one matches entry for entry).
public struct HarmonySecret: Sendable, Hashable, Codable {
  /// The environment variable harmonyd's configuration reads it as.
  public let variable: String
  /// Its name in ACS Secrets.
  public let name: String
  /// Whether harmonyd reads it only at start, so a change needs a restart;
  /// the others are reloaded every 5 minutes.
  public let readAtStartOnly: Bool

  /// Every secret harmonyd reads, in the server's order.
  public static let all: [HarmonySecret] = [
    HarmonySecret(variable: "PARALLEL_API_KEY", name: "harmony-parallel-api-key", readAtStartOnly: false),
    HarmonySecret(variable: "HARMONY_OPENROUTER_KEY", name: "harmony-openrouter-key", readAtStartOnly: false),
    HarmonySecret(variable: "HARMONY_ACCOUNT_TOKENS", name: "harmony-account-tokens", readAtStartOnly: false),
    // KwiftDB takes the replication secret once, when its host binds.
    HarmonySecret(variable: "HARMONY_REPLICATION_SECRET", name: "harmony-replication-secret", readAtStartOnly: true),
    // The Claude login is imported once, at start.
    HarmonySecret(variable: "HARMONY_IMPORT_CLAUDE_REFRESH", name: "harmony-import-claude-refresh", readAtStartOnly: true),
  ]

  /// The secret `text` names, by its variable or its ACS name.
  public static func named(_ text: String) throws -> HarmonySecret {
    guard let secret = all.first(where: { $0.variable == text || $0.name == text }) else {
      throw HarmonySecretError.notAHarmonySecret(text)
    }
    return secret
  }

  /// How a change to it reaches harmonyd, for the commands' output.
  public var takesEffect: String {
    readAtStartOnly
      ? "run `harmony server restart` to apply"
      : "harmonyd picks it up within 5 minutes, no restart needed"
  }
}
