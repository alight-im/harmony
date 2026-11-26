import Foundation
import HarmonyAuth

/// The server's settings, read from the environment.
struct ServerConfiguration: Sendable {
  /// Where the database of record lives.
  var dataDirectory: URL
  /// The root of the local `FileStore` that keeps the bytes of attachments
  /// (`HARMONY_FILES_DIRECTORY`, default `files` inside the data directory).
  var filesDirectory: URL
  /// The root context export sessions write under
  /// (`HARMONY_EXPORTS_DIRECTORY`, default `exports` inside the data
  /// directory).
  var exportsDirectory: URL
  /// This instance's id in its replication group.
  var instance: String
  /// The UDP port sync (QUIC, ALPN `kiradb`) listens on.
  var syncPort: Int
  /// The TLS certificate presented to apps.
  var serverName: String
  var certificateChainPath: String
  var privateKeyPath: String
  /// The HTTP port for health checks and attachment uploads.
  var httpHost: String
  var httpPort: Int
  /// The replication group this instance belongs to, or nil for a lone
  /// server (`ReplicationSettings`).
  var replication: ReplicationSettings?
  /// The Clerk instance whose session tokens sign apps in
  /// (`CLERK_PUBLISHABLE_KEY`, the key the app ships with).
  var clerk: ClerkIssuer?
  /// Fixed accounts allowed to sign in by token (`AccountTokens`), for
  /// development and service clients.
  var accountTokens: String?
  /// The Parallel API key the web tools use (`PARALLEL_API_KEY`); without
  /// one, replies cannot search the web.
  var parallelKey: String?
  /// Harmony's own OpenRouter key (`HARMONY_OPENROUTER_KEY`), which serves
  /// OpenRouter's free models to every account (docs/DATA.md, Accounts:
  /// Harmony-served models); without one, Harmony serves none.
  var harmonyOpenRouterKey: String? = nil

  /// Reads the configuration, failing on a missing required setting.
  static func load(from environment: [String: String] = ProcessInfo.processInfo.environment) throws -> ServerConfiguration {
    func required(_ name: String) throws -> String {
      guard let value = environment[name], !value.isEmpty else { throw ConfigurationError.missing(name) }
      return value
    }
    func port(_ name: String, default fallback: Int) throws -> Int {
      guard let text = environment[name] else { return fallback }
      guard let value = Int(text), (0...65_535).contains(value) else { throw ConfigurationError.invalid(name) }
      return value
    }
    var clerk: ClerkIssuer?
    if let key = environment["CLERK_PUBLISHABLE_KEY"], !key.isEmpty {
      guard let issuer = ClerkIssuer(publishableKey: key) else { throw ConfigurationError.invalid("CLERK_PUBLISHABLE_KEY") }
      clerk = issuer
    }
    let accountTokens = environment["HARMONY_ACCOUNT_TOKENS"].flatMap { $0.isEmpty ? nil : $0 }
    guard clerk != nil || accountTokens != nil else {
      throw ConfigurationError.missing("CLERK_PUBLISHABLE_KEY or HARMONY_ACCOUNT_TOKENS")
    }
    let instance = environment["HARMONY_INSTANCE"] ?? ProcessInfo.processInfo.hostName
    let replication = try ReplicationSettings.load(from: environment, instance: instance)
    let dataDirectory = URL(fileURLWithPath: environment["HARMONY_DATA_DIRECTORY"] ?? ".harmony-data", isDirectory: true)
    let filesDirectory = environment["HARMONY_FILES_DIRECTORY"].flatMap { $0.isEmpty ? nil : $0 }
      .map { URL(fileURLWithPath: $0, isDirectory: true) }
      ?? dataDirectory.appending(path: "files", directoryHint: .isDirectory)
    return ServerConfiguration(
      dataDirectory: dataDirectory,
      filesDirectory: filesDirectory,
      exportsDirectory: environment["HARMONY_EXPORTS_DIRECTORY"].flatMap { $0.isEmpty ? nil : $0 }
        .map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? dataDirectory.appending(path: "exports", directoryHint: .isDirectory),
      instance: instance,
      syncPort: try port("HARMONY_SYNC_PORT", default: 4433),
      serverName: try required("HARMONY_TLS_SERVER_NAME"),
      certificateChainPath: try required("HARMONY_TLS_CHAIN"),
      privateKeyPath: try required("HARMONY_TLS_KEY"),
      httpHost: environment["HARMONY_HTTP_HOST"] ?? "127.0.0.1",
      httpPort: try port("HARMONY_HTTP_PORT", default: 3000),
      replication: replication,
      clerk: clerk,
      accountTokens: accountTokens,
      parallelKey: environment["PARALLEL_API_KEY"].flatMap { $0.isEmpty ? nil : $0 },
      harmonyOpenRouterKey: environment["HARMONY_OPENROUTER_KEY"].flatMap { $0.isEmpty ? nil : $0 }
    )
  }
}

/// A setting the server cannot start without.
enum ConfigurationError: Error, LocalizedError {
  case missing(String)
  case invalid(String)

  var errorDescription: String? {
    switch self {
    case .missing(let name): "\(name) must be set."
    case .invalid(let name): "\(name) is not valid."
    }
  }
}
