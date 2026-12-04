import Foundation

/// Why a `harmony server secrets` command failed. None of these carries a
/// secret's value.
public enum HarmonySecretError: Error, Equatable, LocalizedError {
  /// The name is not one of harmonyd's secrets.
  case notAHarmonySecret(String)

  /// What is wrong with a key to add.
  public enum KeyProblem: Equatable, Sendable {
    case empty
    case severalLines
    /// The named secret's list would exceed what ACS allows.
    case listTooLong(String)
  }

  /// The key given is empty, more than one line, or makes the list longer
  /// than ACS allows.
  case invalidValue(KeyProblem)
  /// ACS has no secret of that name.
  case notSet(String)
  /// The secret is disabled in ACS, so its keys cannot be read or changed.
  case disabled(String)
  /// The secret's value is not UTF-8 text.
  case notText(String)
  /// No key of the secret has that fingerprint.
  case noSuchKey(String, fingerprint: String)
  /// More than one key of the secret has that fingerprint.
  case ambiguousKey(String, fingerprint: String)
  /// The key is the secret's last; removing it deletes the secret, which
  /// needs `--delete-secret`.
  case lastKey(String, fingerprint: String)
  /// No ACS credential to act with.
  case missingToken
  /// The ACS address is not a URL.
  case invalidAddress(String)
  /// ACS answered with an error: what was asked, its status and ACS's own
  /// words.
  case refused(String, status: Int, message: String)

  public var errorDescription: String? {
    switch self {
    case .notAHarmonySecret(let text):
      "\(text) is not one of harmonyd's secrets: \(HarmonySecret.all.map(\.variable).joined(separator: ", "))."
    case .invalidValue(.empty):
      "The key is empty."
    case .invalidValue(.severalLines):
      "The key has more than one line."
    case .invalidValue(.listTooLong(let name)):
      "The key makes \(name) longer than ACS's 64 KiB; remove an old key first."
    case .notSet(let name):
      "ACS has no secret \(name)."
    case .disabled(let name):
      "ACS secret \(name) is disabled, so harmonyd reads none of its keys; enable it in ACS, or delete it and add the keys again."
    case .notText(let name):
      "ACS secret \(name) is not UTF-8 text."
    case .noSuchKey(let name, let fingerprint):
      "ACS secret \(name) has no key \(fingerprint); `harmony server secrets list` shows its keys."
    case .ambiguousKey(let name, let fingerprint):
      "More than one key of ACS secret \(name) has the fingerprint \(fingerprint)."
    case .lastKey(let name, let fingerprint):
      "Key \(fingerprint) is the last one in \(name): pass --delete-secret to delete the secret."
    case .missingToken:
      "No Alight account of this control plane's environment is signed in on this computer: run `harmony login`, or set ACS_TOKEN to an ACS key allowed to read and write secrets."
    case .invalidAddress(let text):
      "\(text) is not an ACS control plane address."
    case .refused(let request, let status, let message):
      "ACS refused \(request) (HTTP \(status)): \(message)"
    }
  }
}
