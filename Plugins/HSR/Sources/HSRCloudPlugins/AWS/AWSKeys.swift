import Foundation

/// Decodes the AWS CLI's JSON into Swift-named properties: the CLI answers
/// most services in PascalCase (`InstanceId`, `TTL`, `DNSName`) and a few in
/// camelCase (Logs, Lightsail); both read as camelCase (`instanceId`, `ttl`,
/// `dnsName`).
enum AWSKeys {
  /// A decoder that maps every key with ``camelCase(_:)``.
  static var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .custom { path in
      AnyKey(stringValue: camelCase(path.last?.stringValue ?? ""))
    }
    return decoder
  }

  /// `key` with its leading capitals lowered: `InstanceId` → `instanceId`,
  /// `TTL` → `ttl`, `DNSName` → `dnsName`, `ETag` → `eTag`.
  static func camelCase(_ key: String) -> String {
    let characters = Array(key)
    var leading = 0
    while leading < characters.count, characters[leading].isUppercase { leading += 1 }
    guard leading > 0 else { return key }
    // In `DNSName` the `N` starts the next word: keep it capital.
    let lowered = leading > 1 && leading < characters.count ? leading - 1 : leading
    return String(characters[..<lowered]).lowercased() + String(characters[lowered...])
  }

  private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }
}
