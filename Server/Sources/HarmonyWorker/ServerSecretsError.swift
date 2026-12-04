import Foundation

/// Why harmonyd could not read or use its secrets. None of these carries a
/// secret's value.
public enum ServerSecretsError: Error, Sendable, Equatable, LocalizedError {
  /// `HARMONY_SECRETS_FROM` is neither `acs` nor `environment`.
  case invalidSource(String)
  /// Secrets come from ACS, but the ACS credential is not set.
  case missingCredential(String)
  /// `ACS_VAULT_URL` is not an https URL (or a localhost one).
  case invalidAddress(String)
  /// ACS answered a secret's read with a status other than found, not
  /// found or disabled: its status and ACS's own words.
  case refused(name: String, status: Int, message: String)
  /// A secret's value is not UTF-8 text.
  case notText(name: String)
  /// A request needs a key of the secret `name`, and it has none.
  case noKeys(name: String)
  /// A key of the secret `variable` is not in the form it needs.
  case invalidKeys(variable: String, reason: String)

  public var errorDescription: String? {
    switch self {
    case .invalidSource(let text):
      "\(SecretSource.variable) is \"\(text)\"; it must be acs or environment."
    case .missingCredential(let variable):
      """
      \(variable) must be set to read secrets from ACS \
      (or \(SecretSource.variable)=environment for local development).
      """
    case .invalidAddress(let text):
      "ACS_VAULT_URL \"\(text)\" is not an https URL."
    case .refused(let name, let status, let message):
      "ACS refused reading secret \(name) (HTTP \(status)): \(message)"
    case .notText(let name):
      "ACS secret \(name) is not UTF-8 text."
    case .noKeys(let name):
      "ACS secret \(name) holds no key."
    case .invalidKeys(let variable, let reason):
      "\(variable) is not valid: \(reason)."
    }
  }
}
