import AI
import Foundation
import Logging

/// Reads harmonyd's secrets at start, before anything reads the environment.
///
/// With ``SecretSource/acs`` (the default) every ``ServerSecret`` comes from
/// ACS Secrets under its fixed name, read with the server's ACS credential
/// (``ACSSecretReader``), and is read again on a timer
/// (``ServerSecretsReload``). A secret variable still present in the
/// environment is dropped and logged: on the box there is no fallback to an
/// env file. A secret ACS does not have, has disabled or leaves empty has no
/// keys, and the log says what the server goes without. Any other failure to
/// read is logged with the real error and stops the start, so harmonyd never
/// runs on a guess about what it was meant to have.
///
/// With ``SecretSource/environment``, set explicitly for local development,
/// each secret variable is read as the same list of keys, one per line, and
/// is not reloaded.
///
/// Keys are logged only by fingerprint (``SecretKeys/fingerprint(of:)``).
public enum ServerSecrets {
  /// How often the keys are read again from ACS.
  public static let reloadInterval: Duration = .seconds(300)

  /// The secrets for `environment`, read from their source.
  public static func resolve(
    _ environment: [String: String],
    transport: any HTTPTransport,
    logger: Logger = Logger(label: "harmony.secrets")
  ) async throws -> ResolvedServerSecrets {
    switch try SecretSource.load(from: environment) {
    case .environment:
      logger.warning(
        "secrets come from the environment (\(SecretSource.variable)=environment): for local development only")
      var resolved = environment
      var lists: [String: SecretKeys] = [:]
      for secret in ServerSecret.all {
        guard let value = environment[secret.variable] else { continue }
        let keys = SecretKeys(parsing: value)
        lists[secret.variable] = keys
        resolved[secret.variable] = keys.newest
      }
      return ResolvedServerSecrets(environment: resolved, keys: ServerKeys(lists), reload: nil)
    case .acs:
      let reader = try reader(for: environment, transport: transport)
      return try await resolveFromACS(environment, reader: reader, logger: logger)
    }
  }

  /// The reader for the ACS credential in `environment`: `ACS_VAULT_URL` and
  /// `ACS_VAULT_TOKEN`, the one credential that stays in the env file.
  static func reader(for environment: [String: String], transport: any HTTPTransport) throws -> ACSSecretReader {
    guard let address = environment["ACS_VAULT_URL"], !address.isEmpty else {
      throw ServerSecretsError.missingCredential("ACS_VAULT_URL")
    }
    guard let token = environment["ACS_VAULT_TOKEN"], !token.isEmpty else {
      throw ServerSecretsError.missingCredential("ACS_VAULT_TOKEN")
    }
    guard let url = URL(string: address), url.scheme == "https" || url.host() == "localhost" else {
      throw ServerSecretsError.invalidAddress(address)
    }
    return ACSSecretReader(baseURL: url, token: token, transport: transport)
  }

  /// Every secret read from ACS: the keys, and `environment` with each
  /// secret variable holding its newest key.
  static func resolveFromACS(
    _ environment: [String: String], reader: ACSSecretReader, logger: Logger
  ) async throws -> ResolvedServerSecrets {
    var resolved = environment
    var lists: [String: SecretKeys] = [:]
    for secret in ServerSecret.all {
      if resolved.removeValue(forKey: secret.variable) != nil {
        logger.warning(
          """
          \(secret.variable) in the environment is ignored: harmonyd reads it from ACS secret \(secret.name). \
          Remove it from the env file.
          """)
      }
      let value: ACSSecretValue
      do {
        value = try await reader.value(of: secret.name)
      } catch {
        logger.error(
          "could not read ACS secret \(secret.name) (\(secret.variable)) from \(reader.baseURL.absoluteString)",
          metadata: ["error": "\(error)"])
        throw error
      }
      let keys = Self.keys(in: value)
      lists[secret.variable] = keys
      resolved[secret.variable] = keys.newest
      switch value {
      case .text where keys.isEmpty:
        logger.warning("ACS secret \(secret.name) (\(secret.variable)) is empty, so \(secret.withoutIt)")
      case .text:
        logger.info("read \(secret.variable) from ACS secret \(secret.name): keys \(keys.described)")
      case .notSet:
        logger.notice("ACS secret \(secret.name) (\(secret.variable)) is not set, so \(secret.withoutIt)")
      case .disabled:
        logger.warning("ACS secret \(secret.name) (\(secret.variable)) is disabled, so \(secret.withoutIt)")
      }
    }
    let keys = ServerKeys(lists)
    return ResolvedServerSecrets(
      environment: resolved, keys: keys,
      reload: ServerSecretsReload(reader: reader, keys: keys, interval: reloadInterval, logger: logger))
  }

  /// The keys a secret holds: none when it is not set or disabled.
  static func keys(in value: ACSSecretValue) -> SecretKeys {
    switch value {
    case .text(let text): SecretKeys(parsing: text)
    case .notSet, .disabled: .none
    }
  }
}
