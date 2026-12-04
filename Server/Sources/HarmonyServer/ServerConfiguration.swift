import Foundation
import HarmonyAuth
import HarmonyWorker

/// The server's settings, read from the environment once `ServerSecrets` has
/// put the newest key of each ACS secret into it (`ServerSecret.all`). Only
/// whether a secret is set is read from here; what sends or checks a key asks
/// `ServerKeys`, which the reload keeps current.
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
  /// The Alight Account user pool whose access tokens sign apps in
  /// (`ALIGHT_ACCOUNT_ISSUER`, `ALIGHT_ACCOUNT_CLIENT_IDS`), or nil.
  var alightAccount: AlightAccountPool? = nil
  /// The operator's links of Alight Accounts to existing accounts
  /// (`HARMONY_ACCOUNT_LINKS`, `subject=owner` pairs), written once at start.
  var accountLinks: AlightAccountOperatorLinks? = nil
  /// Whether an Alight Account with no link gets a new account
  /// (`HARMONY_ALIGHT_NEW_ACCOUNTS`, `on` by default; `off` refuses it and
  /// logs its subject, so the operator can link it first).
  var alightNewAccounts = true
  /// The newest line of fixed account tokens (`AccountTokens`), for
  /// development and service clients; set when any are.
  var accountTokens: String?
  /// The newest Parallel API key (`PARALLEL_API_KEY`, from ACS secret
  /// `harmony-parallel-api-key`); without one at start, replies cannot search
  /// the web.
  var parallelKey: String?
  /// Harmony's own newest OpenRouter key (`HARMONY_OPENROUTER_KEY`, from ACS
  /// secret `harmony-openrouter-key`), which serves
  /// OpenRouter's free models to every account (docs/DATA.md, Accounts:
  /// Harmony-served models); without one, Harmony serves none.
  var harmonyOpenRouterKey: String? = nil
  /// Public hooks (docs/HOOKS.md): where Alight Account's delegation keys
  /// are (`ALIGHT_DELEGATION_KEYS_URL`) and which services may call hooks,
  /// with their callback origins (`HARMONY_HOOK_CALLERS`,
  /// `cairn=https://cairn.example`); nil turns hooks off.
  var hooks: HookConfiguration? = nil
  /// Inactivity period in milliseconds before an idle conversation's messages
  /// are archived out of KwiftDB into immutable cold blob storage
  /// (`HARMONY_COLD_AFTER_SECONDS`, default 7 days; `0` disables archival).
  var coldAfterMs: Int64 = 7 * 86_400 * 1_000
  /// Optional ACS Storage Vault target for cold conversation blobs
  /// (`ACS_VAULT_URL`, `ACS_VAULT_ID`, `ACS_VAULT_TOKEN`, optional `ACS_VAULT_TIER`).
  /// When nil, cold blobs are stored in the server's local `FileStore`.
  var acsVault: ACSVaultConfiguration? = nil
  /// Where accounts' Cloud computers are made (`HARMONY_CLOUD_ACS_URL`,
  /// `HARMONY_CLOUD_ACS_PROJECT`, `HARMONY_CLOUD_ACS_TOKEN`, optional
  /// `HARMONY_CLOUD_TEMPLATE`); nil when this server makes none.
  var cloud: CloudSandboxConfiguration? = nil

  /// Reads the configuration, failing on a missing required setting.
  /// `environment` is the process environment with the secrets resolved
  /// (`ServerSecrets.resolve`).
  static func load(from environment: [String: String]) throws -> ServerConfiguration {
    func required(_ name: String) throws -> String {
      guard let value = environment[name], !value.isEmpty else { throw ConfigurationError.missing(name) }
      return value
    }
    func port(_ name: String, default fallback: Int) throws -> Int {
      guard let text = environment[name] else { return fallback }
      guard let value = Int(text), (0...65_535).contains(value) else { throw ConfigurationError.invalid(name) }
      return value
    }
    let alightAccount = try alightAccountPool(environment)
    var accountLinks: AlightAccountOperatorLinks?
    if let text = environment["HARMONY_ACCOUNT_LINKS"], !text.isEmpty {
      guard alightAccount != nil else { throw ConfigurationError.missing("ALIGHT_ACCOUNT_ISSUER (HARMONY_ACCOUNT_LINKS needs it)") }
      guard let links = AlightAccountOperatorLinks(text) else { throw ConfigurationError.invalid("HARMONY_ACCOUNT_LINKS") }
      accountLinks = links
    }
    let accountTokens = environment["HARMONY_ACCOUNT_TOKENS"].flatMap { $0.isEmpty ? nil : $0 }
    guard alightAccount != nil || accountTokens != nil else {
      throw ConfigurationError.missing("ALIGHT_ACCOUNT_ISSUER or HARMONY_ACCOUNT_TOKENS")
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
      alightAccount: alightAccount,
      accountLinks: accountLinks,
      alightNewAccounts: try alightNewAccountsSetting(environment),
      accountTokens: accountTokens,
      parallelKey: environment["PARALLEL_API_KEY"].flatMap { $0.isEmpty ? nil : $0 },
      harmonyOpenRouterKey: environment["HARMONY_OPENROUTER_KEY"].flatMap { $0.isEmpty ? nil : $0 },
      hooks: try hookConfiguration(environment),
      coldAfterMs: try coldAfterSetting(environment),
      acsVault: try acsVaultConfiguration(environment),
      cloud: try cloudConfiguration(environment)
    )
  }
}

extension ServerConfiguration {
  /// The hook settings the environment names, or nil when hooks are off.
  static func hookConfiguration(_ environment: [String: String]) throws -> HookConfiguration? {
    guard let keys = environment["ALIGHT_DELEGATION_KEYS_URL"], !keys.isEmpty else { return nil }
    guard let url = URL(string: keys), url.scheme == "https" || url.host() == "localhost" else {
      throw ConfigurationError.invalid("ALIGHT_DELEGATION_KEYS_URL")
    }
    let callers = HookTokenVerifier.callers(from: environment["HARMONY_HOOK_CALLERS"] ?? "")
    guard !callers.isEmpty else { throw ConfigurationError.missing("HARMONY_HOOK_CALLERS (ALIGHT_DELEGATION_KEYS_URL needs it)") }
    return HookConfiguration(keysURL: url, callers: callers)
  }

  /// The Alight Account pool the environment names, or nil when
  /// `ALIGHT_ACCOUNT_ISSUER` is unset.
  static func alightAccountPool(_ environment: [String: String]) throws -> AlightAccountPool? {
    guard let issuer = environment["ALIGHT_ACCOUNT_ISSUER"], !issuer.isEmpty else { return nil }
    let clients = (environment["ALIGHT_ACCOUNT_CLIENT_IDS"] ?? "").split(separator: ",").map(String.init)
    guard let pool = AlightAccountPool(issuer: issuer, clientIDs: clients) else {
      throw ConfigurationError.invalid("ALIGHT_ACCOUNT_ISSUER or ALIGHT_ACCOUNT_CLIENT_IDS")
    }
    return pool
  }

  /// `HARMONY_ALIGHT_NEW_ACCOUNTS`: `on` (the default) or `off`.
  static func alightNewAccountsSetting(_ environment: [String: String]) throws -> Bool {
    switch environment["HARMONY_ALIGHT_NEW_ACCOUNTS"] ?? "" {
    case "", "on": true
    case "off": false
    default: throw ConfigurationError.invalid("HARMONY_ALIGHT_NEW_ACCOUNTS (on or off)")
    }
  }

  /// `HARMONY_COLD_AFTER_SECONDS`: idle duration before archiving a conversation
  /// into cold blob storage (default 7 days; `0` disables automatic archival).
  static func coldAfterSetting(_ environment: [String: String]) throws -> Int64 {
    guard let text = environment["HARMONY_COLD_AFTER_SECONDS"], !text.isEmpty else {
      return 7 * 86_400 * 1_000
    }
    guard let seconds = Int64(text), seconds >= 0 else {
      throw ConfigurationError.invalid("HARMONY_COLD_AFTER_SECONDS")
    }
    return seconds * 1_000
  }

  /// Cloud computer configuration: all of `HARMONY_CLOUD_ACS_URL`,
  /// `HARMONY_CLOUD_ACS_PROJECT` and `HARMONY_CLOUD_ACS_TOKEN`, or none of them.
  static func cloudConfiguration(_ environment: [String: String]) throws -> CloudSandboxConfiguration? {
    func value(_ name: String) -> String? { environment[name].flatMap { $0.isEmpty ? nil : $0 } }
    let urlText = value("HARMONY_CLOUD_ACS_URL")
    let project = value("HARMONY_CLOUD_ACS_PROJECT")
    let token = value("HARMONY_CLOUD_ACS_TOKEN")
    if urlText == nil && project == nil && token == nil { return nil }
    guard let urlText, let baseURL = URL(string: urlText), baseURL.scheme == "https" || baseURL.host() == "localhost"
    else { throw ConfigurationError.invalid("HARMONY_CLOUD_ACS_URL") }
    guard let project else { throw ConfigurationError.missing("HARMONY_CLOUD_ACS_PROJECT") }
    guard let token else { throw ConfigurationError.missing("HARMONY_CLOUD_ACS_TOKEN") }
    return CloudSandboxConfiguration(
      baseURL: baseURL, project: project, token: token, template: value("HARMONY_CLOUD_TEMPLATE") ?? "harmony-cloud")
  }

  /// ACS Storage Vault configuration (`ACS_VAULT_URL`, `ACS_VAULT_ID`,
  /// `ACS_VAULT_TOKEN`, optional `ACS_VAULT_TIER`), or nil when unset.
  static func acsVaultConfiguration(_ environment: [String: String]) throws -> ACSVaultConfiguration? {
    let urlText = environment["ACS_VAULT_URL"].flatMap { $0.isEmpty ? nil : $0 }
    let vaultID = environment["ACS_VAULT_ID"].flatMap { $0.isEmpty ? nil : $0 }
    let token = environment["ACS_VAULT_TOKEN"].flatMap { $0.isEmpty ? nil : $0 }
    if urlText == nil && vaultID == nil && token == nil { return nil }
    guard let urlText, let baseURL = URL(string: urlText), baseURL.scheme == "https" || baseURL.host() == "localhost" else {
      throw ConfigurationError.invalid("ACS_VAULT_URL")
    }
    guard let vaultID else { throw ConfigurationError.missing("ACS_VAULT_ID") }
    guard let token else { throw ConfigurationError.missing("ACS_VAULT_TOKEN") }
    let tier = environment["ACS_VAULT_TIER"].flatMap { $0.isEmpty ? nil : $0 } ?? "cold"
    return ACSVaultConfiguration(baseURL: baseURL, vaultID: vaultID, token: token, tier: tier)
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

/// Where hook sessions' delegation keys come from and who may call hooks.
struct HookConfiguration: Sendable, Equatable {
  var keysURL: URL
  var callers: [String: [String]]
}
