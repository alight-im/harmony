import Crypto
import Foundation

/// The keys a harmonyd secret holds, newest first: its ACS value has one key
/// per line, blank lines and the whitespace around a key ignored. It matches
/// the server's `SecretKeys`, fingerprints included.
///
/// It lives only in memory while a command runs: the commands show keys by
/// ``fingerprint(of:)`` and never print or save a value.
public struct HarmonySecretKeys: Sendable, Equatable {
  /// The keys, newest first, each once.
  let keys: [String]

  /// The keys in `keys`, newest first; empty and repeated keys are dropped.
  init(_ keys: [String]) {
    var seen: Set<String> = []
    self.keys = keys
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  /// The keys a secret's value lists, one per line.
  init(parsing value: String) {
    self.init(value.components(separatedBy: .newlines))
  }

  /// Each key's fingerprint, newest first.
  public var fingerprints: [String] { keys.map(Self.fingerprint(of:)) }

  /// The value that stores these keys: one per line, newest first.
  var value: String { keys.joined(separator: "\n") }

  /// The name a key is shown by: the first 8 hex digits of SHA-256 over its
  /// UTF-8, as harmonyd logs it.
  public static func fingerprint(of key: String) -> String {
    SHA256.hash(data: Data(key.utf8)).prefix(4).map { byte in
      let hex = String(byte, radix: 16)
      return hex.count == 1 ? "0" + hex : hex
    }.joined()
  }
}
