import Foundation

/// The addresses a custom endpoint may never be: link-local ones, where
/// cloud machines serve their credentials, the other metadata addresses,
/// and ones that name no single computer (docs/apps Data, Custom endpoints).
///
/// Loopback and private network addresses are allowed: a model server on the
/// person's own computer or network is what an endpoint is for.
public enum BlockedAddress {
  private static let metadataNames: Set<String> = ["metadata", "metadata.google.internal"]

  /// Whether the host of an address, as a person wrote it, is refused. A
  /// name that resolves to a refused address is caught by ``blocks(ip:)``
  /// where it is resolved.
  public static func blocks(host: String) -> Bool {
    var name = host.lowercased()
    while name.hasSuffix(".") { name.removeLast() }
    if metadataNames.contains(name) { return true }
    if name.contains(":") || ipv4(name) != nil { return blocks(ip: name) }
    // `2852039166`, `0xa9fe.1` and other spellings of an IPv4 address that a
    // resolver accepts: none is a host name, so none is taken.
    let last = name.split(separator: ".").last.map(String.init) ?? name
    return last.allSatisfy(\.isNumber) || last.hasPrefix("0x")
  }

  /// Whether an IP address, as a resolver wrote it, is refused. Text that is
  /// no IP address is refused too.
  public static func blocks(ip: String) -> Bool {
    let text = String(ip.lowercased().prefix { $0 != "%" })
    if let four = ipv4(text) { return blocks(four) }
    guard let groups = ipv6(text) else { return true }
    // The unspecified address, link-local, multicast and the cloud metadata
    // addresses of AWS and Google.
    if groups.allSatisfy({ $0 == 0 }) { return true }
    if groups[0] & 0xffc0 == 0xfe80 || groups[0] & 0xff00 == 0xff00 { return true }
    if groups[0] == 0xfd00 && groups[1] == 0x0ec2 { return true }
    if groups[0] == 0xfd20 && groups[1] == 0x00ce { return true }
    // An IPv4 address carried inside an IPv6 one.
    let embedded: (Int, Int)? =
      if groups[0..<5].allSatisfy({ $0 == 0 }) && (groups[5] == 0xffff || groups[5] == 0) && groups[6] != 0 {
        (6, 7)
      } else if groups[0] == 0x0064 && groups[1] == 0xff9b {
        (6, 7)
      } else if groups[0] == 0x2002 {
        (1, 2)
      } else {
        nil
      }
    guard let (high, low) = embedded else { return false }
    return blocks([groups[high] >> 8, groups[high] & 0xff, groups[low] >> 8, groups[low] & 0xff])
  }

  private static func blocks(_ four: [UInt16]) -> Bool {
    four[0] == 0 || four[0] >= 224 || (four[0] == 169 && four[1] == 254) || four == [100, 100, 100, 200]
      || four == [192, 0, 0, 192] || four == [168, 63, 129, 16]
  }

  /// The four parts of a plain dotted address, or nil.
  private static func ipv4(_ text: String) -> [UInt16]? {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return nil }
    let values = parts.compactMap { part -> UInt16? in
      guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isNumber), part == "0" || part.first != "0",
        let value = UInt16(part), value <= 255
      else { return nil }
      return value
    }
    return values.count == 4 ? values : nil
  }

  /// The eight groups of an IPv6 address, or nil.
  private static func ipv6(_ text: String) -> [UInt16]? {
    let halves = text.components(separatedBy: "::")
    guard halves.count <= 2 else { return nil }
    func groups(_ half: String) -> [UInt16]? {
      if half.isEmpty { return [] }
      var result: [UInt16] = []
      let parts = half.split(separator: ":", omittingEmptySubsequences: false)
      for (index, part) in parts.enumerated() {
        if index == parts.count - 1, let four = ipv4(String(part)) {
          result += [four[0] << 8 | four[1], four[2] << 8 | four[3]]
        } else if !part.isEmpty, part.count <= 4, let value = UInt16(part, radix: 16) {
          result.append(value)
        } else {
          return nil
        }
      }
      return result
    }
    guard let head = groups(halves[0]) else { return nil }
    if halves.count == 1 { return head.count == 8 ? head : nil }
    guard let tail = groups(halves[1]), head.count + tail.count < 8 else { return nil }
    return head + Array(repeating: 0, count: 8 - head.count - tail.count) + tail
  }
}
