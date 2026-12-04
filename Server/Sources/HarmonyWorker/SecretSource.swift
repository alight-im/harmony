/// Where harmonyd reads its ``ServerSecret``s from: `HARMONY_SECRETS_FROM`.
public enum SecretSource: String, Sendable, Equatable {
  /// ACS Secrets, through the ACS credential in `ACS_VAULT_URL` and
  /// `ACS_VAULT_TOKEN`. The default, and the only source on the box.
  case acs
  /// The process environment, as plain variables: `HARMONY_SECRETS_FROM=environment`,
  /// for local development only. It must be set explicitly; the server never
  /// falls back to it.
  case environment

  /// The variable that chooses the source.
  public static let variable = "HARMONY_SECRETS_FROM"

  /// The source `environment` names: `acs` when the variable is unset or
  /// empty.
  public static func load(from environment: [String: String]) throws -> SecretSource {
    let text = environment[variable] ?? ""
    if text.isEmpty { return .acs }
    guard let source = SecretSource(rawValue: text) else { throw ServerSecretsError.invalidSource(text) }
    return source
  }
}
