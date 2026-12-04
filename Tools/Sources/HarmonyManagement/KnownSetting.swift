/// A variable harmonyd reads that has a default, listed by `env` so the user
/// can see what runs when nothing is saved (`ServerConfiguration`).
public struct KnownSetting: Sendable, Equatable {
  /// The variable name.
  public let key: String
  /// The value harmonyd uses when it is unset.
  public let defaultValue: String

  /// Every defaulted variable of the server.
  public static let all: [KnownSetting] = [
    KnownSetting(key: "HARMONY_HTTP_HOST", defaultValue: "127.0.0.1"),
    KnownSetting(key: "HARMONY_HTTP_PORT", defaultValue: "3000"),
    KnownSetting(key: "HARMONY_SYNC_PORT", defaultValue: "4433"),
    KnownSetting(key: "HARMONY_DATA_DIRECTORY", defaultValue: ".harmony-data"),
    KnownSetting(key: "HARMONY_FILES_DIRECTORY", defaultValue: "<HARMONY_DATA_DIRECTORY>/files"),
    KnownSetting(key: "HARMONY_LOG_LEVEL", defaultValue: "info"),
    // Where API keys and tokens come from: ACS Secrets, or `environment`
    // for local development only (`ServerSecrets`).
    KnownSetting(key: "HARMONY_SECRETS_FROM", defaultValue: "acs"),
  ]
}
