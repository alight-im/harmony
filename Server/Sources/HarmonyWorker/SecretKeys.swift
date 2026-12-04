import Crypto
import Foundation

/// The live keys of one secret, newest first.
///
/// An ACS secret's value holds one key per line, newest first; blank lines
/// and the whitespace around a key are ignored, so a single key with no
/// newline is a list of one. Rotation adds the new key at the top, waits for
/// every server to reload, then removes the old one (docs/DATA.md, Server
/// setup: API keys).
///
/// A key is named by its ``fingerprint(of:)``, never by its value: logs and
/// the `harmony server secrets` commands show only fingerprints.
public struct SecretKeys: Sendable, Equatable {
  /// The keys, newest first, each once.
  public let keys: [String]

  /// The keys in `keys`, newest first; empty and repeated keys are dropped.
  public init(_ keys: [String]) {
    var seen: Set<String> = []
    self.keys = keys
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  /// The keys a secret's value lists, one per line.
  public init(parsing value: String) {
    self.init(value.components(separatedBy: .newlines))
  }

  /// No keys.
  public static let none = SecretKeys([])

  /// The newest key, the one requests go out with first.
  public var newest: String? { keys.first }

  /// Whether there are no keys.
  public var isEmpty: Bool { keys.isEmpty }

  /// Each key's fingerprint, in order.
  public var fingerprints: [String] { keys.map(Self.fingerprint(of:)) }

  /// `fingerprints` as one line for a log, or `none`.
  public var described: String { isEmpty ? "none" : fingerprints.joined(separator: ", ") }

  /// The name a key is shown by: the first 8 hex digits of SHA-256 over its
  /// UTF-8. It tells keys apart without revealing them.
  public static func fingerprint(of key: String) -> String {
    SHA256.hash(data: Data(key.utf8)).prefix(4).map { byte in
      let hex = String(byte, radix: 16)
      return hex.count == 1 ? "0" + hex : hex
    }.joined()
  }
}
