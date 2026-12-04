/// A secret harmonyd runs with: a list of API keys or tokens it reads from
/// ACS Secrets under a fixed name, never from a plain-text env file on the box
/// (``ServerSecrets``). The value holds one key per line, newest first
/// (``SecretKeys``).
///
/// The `harmony server secrets` commands (Tools, `HarmonySecret`) list, add
/// and remove keys under the same names; the two tables change together.
public struct ServerSecret: Sendable, Hashable {
  /// The environment variable the server's configuration reads it as, such
  /// as `PARALLEL_API_KEY`. It holds the newest key.
  public let variable: String
  /// Its name in ACS Secrets, such as `harmony-parallel-api-key`.
  public let name: String
  /// What the server goes without when the secret is not set, for the
  /// startup log.
  public let withoutIt: String

  /// Parallel's API key, for the web tools. Sent out: the newest key first,
  /// the next one when Parallel refuses it (``KeyFallback``).
  public static let parallel = ServerSecret(
    variable: "PARALLEL_API_KEY", name: "harmony-parallel-api-key",
    withoutIt: "replies have no web tools")
  /// Harmony's own OpenRouter key. Sent out like ``parallel``.
  public static let openRouter = ServerSecret(
    variable: "HARMONY_OPENROUTER_KEY", name: "harmony-openrouter-key",
    withoutIt: "Harmony serves no OpenRouter models of its own")
  /// Fixed account tokens: each line lists `token=account` pairs. Checked: a
  /// session signs in with a token from any line (``AccountTokens``).
  public static let accountTokens = ServerSecret(
    variable: "HARMONY_ACCOUNT_TOKENS", name: "harmony-account-tokens",
    withoutIt: "no fixed account signs in by token")
  /// The replication group's shared secret. KwiftDB takes one secret when the
  /// replication host binds, so only the newest key is used, read at start.
  public static let replication = ServerSecret(
    variable: "HARMONY_REPLICATION_SECRET", name: "harmony-replication-secret",
    withoutIt: "this instance cannot join a replication group")
  /// Claude refresh tokens to import for the owner, tried in order at start.
  public static let claudeImport = ServerSecret(
    variable: "HARMONY_IMPORT_CLAUDE_REFRESH", name: "harmony-import-claude-refresh",
    withoutIt: "no Claude login is imported for the owner")

  /// Every secret harmonyd reads. Plain settings (directories, ports, URLs)
  /// stay in the env file, and so does `ACS_VAULT_TOKEN`, the credential the
  /// server reads these with.
  public static let all: [ServerSecret] = [parallel, openRouter, accountTokens, replication, claudeImport]
}
