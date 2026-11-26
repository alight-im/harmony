import Crypto
import Foundation

/// The `keyHash` a tunnel device stores: the SHA-256 of its key's bytes as
/// unpadded base64url (docs/DATA.md, Tunnel).
public enum TunnelKeyHash {
  /// The hash of `key`, the key as base64url text; nil when it is not
  /// base64url.
  public static func of(key: String) -> String? {
    guard let bytes = Data(base64URLEncoded: key), !bytes.isEmpty else { return nil }
    return Data(SHA256.hash(data: bytes)).base64URLEncodedString
  }

  /// Whether `key` hashes to `stored`, compared without stopping at the
  /// first difference.
  public static func matches(key: String, stored: String) -> Bool {
    guard let hash = of(key: key) else { return false }
    let left = Array(hash.utf8)
    let right = Array(stored.utf8)
    guard left.count == right.count else { return false }
    return zip(left, right).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
  }
}
