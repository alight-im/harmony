import Foundation

/// One of harmonyd's secrets as ACS holds it, for `harmony server secrets
/// list`: its keys by fingerprint, newest first, never their values.
public struct HarmonySecretStatus: Sendable, Equatable, Encodable {
  /// Whether ACS holds the secret.
  public enum State: String, Sendable, Encodable {
    /// Set, and harmonyd reads its keys.
    case set
    /// ACS has no secret of that name.
    case notSet = "not set"
    /// Set but disabled, so harmonyd goes without it.
    case disabled
  }

  /// The environment variable harmonyd reads it as.
  public var variable: String
  /// Its name in ACS Secrets.
  public var name: String
  /// Whether ACS holds it.
  public var state: State
  /// The ACS version that holds the current list, when set.
  public var version: Int?
  /// Its keys' fingerprints, newest first; empty unless set.
  public var keys: [String]

  /// The line `list` prints for it.
  public var line: String {
    let version = version.map(String.init) ?? "?"
    let shown =
      switch state {
      case .set where keys.isEmpty: "no keys  (version \(version))"
      case .set: "\(keys.joined(separator: " "))  (version \(version))"
      case .notSet: "not set"
      case .disabled: "disabled  (version \(version))"
      }
    return variable.padding(toLength: 32, withPad: " ", startingAt: 0)
      + name.padding(toLength: 34, withPad: " ", startingAt: 0) + shown
  }
}
