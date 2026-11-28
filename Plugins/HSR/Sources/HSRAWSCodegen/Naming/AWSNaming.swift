import Foundation

/// Turns AWS's names (`InstanceIds`, `describe-instances`, `t2.micro`) into
/// Swift names that follow the API Design Guidelines: lowerCamelCase members
/// and UpperCamelCase types, acronyms in one case (`instanceIDs`, `vpcID`,
/// `roleARN`, `IPv6Address`), keywords escaped.
enum AWSNaming {
  /// Acronyms written in capitals after the first word (`vpcID`, `roleARN`).
  static let acronyms: Set<String> = [
    "ACL", "ACM", "AMI", "API", "ARN", "AWS", "AZ", "CA", "CIDR", "CPU", "DB", "DNS", "EBS", "EC2", "ECR", "ECS", "EKS",
    "GPU", "HSM", "HTTP", "HTTPS", "IAM", "ICMP", "ID", "IP", "JSON", "KMS", "MAC", "MFA", "NAT", "OIDC", "RDS",
    "S3", "SAML", "SMS", "SNS", "SQL", "SQS", "SSE", "SSH", "SSL", "SSM", "TCP", "TLS", "TTL", "UDP", "URI", "URL",
    "UUID", "VPC", "VPN", "WAF", "XML",
  ]

  /// Words AWS spells with inner capitals, kept as one word.
  static let compounds = [
    "WhatsApp", "DynamoDB", "GraphQL", "PartiQL", "NetBIOS", "OAuth2", "OAuth", "iSCSI", "IPv6", "IPv4", "Ipv6",
    "Ipv4", "macOS", "MacOS", "iOS", "IoT", "OTel",
  ]

  /// Swift's keywords: an identifier spelled like one is escaped.
  static let keywords: Set<String> = [
    "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init", "inout",
    "internal", "let", "open", "operator", "private", "precedencegroup", "protocol", "public", "rethrows", "static",
    "struct", "subscript", "typealias", "var", "break", "case", "catch", "continue", "default", "defer", "do",
    "else", "fallthrough", "for", "guard", "if", "in", "repeat", "return", "throw", "switch", "where", "while", "as",
    "false", "is", "nil", "super", "throws", "true", "try", "Any", "Self", "Type", "Protocol", "self", "await",
    "async", "some", "any",
  ]

  /// The words of a wire or shape name: `DBInstanceIdentifier` → DB,
  /// Instance, Identifier; `logGroupName` → log, Group, Name; `IDs` stays one.
  static func words(_ name: String) -> [String] {
    let characters = Array(name)
    var words: [String] = []
    var index = 0
    func isLower(_ c: Character) -> Bool { c.isLowercase }
    func isUpper(_ c: Character) -> Bool { c.isUppercase }
    func isDigit(_ c: Character) -> Bool { c.isNumber && c.isASCII }
    outer: while index < characters.count {
      let character = characters[index]
      guard character.isLetter || isDigit(character) else {
        index += 1
        continue
      }
      for compound in compounds where String(characters[index...].prefix(compound.count)) == compound {
        let end = index + compound.count
        if end == characters.count || !isLower(characters[end]) {
          var word = compound
          var cursor = end
          while cursor < characters.count, isDigit(characters[cursor]) { word.append(characters[cursor]); cursor += 1 }
          words.append(word)
          index = cursor
          continue outer
        }
      }
      var end = index
      if isUpper(character) {
        while end < characters.count, isUpper(characters[end]) { end += 1 }
        let run = end - index
        if run > 1, end < characters.count, characters[end] == "s",
          end + 1 == characters.count || !isLower(characters[end + 1])
        {
          end += 1  // A plural acronym: IDs, ARNs.
        } else if run > 1, end < characters.count, isLower(characters[end]) {
          end -= 1  // The last capital starts the next word: DBInstance.
        } else if run == 1 {
          while end < characters.count, isLower(characters[end]) { end += 1 }
        }
      } else {
        while end < characters.count, isLower(characters[end]) { end += 1 }
      }
      while end < characters.count, isDigit(characters[end]) { end += 1 }
      if end == index { end += 1 }
      words.append(String(characters[index..<end]))
      index = end
    }
    return words
  }

  /// `words` as one lowerCamelCase name.
  static func lowerCamel(_ words: [String]) -> String {
    join(words, capitalizeFirst: false)
  }

  /// `words` as one UpperCamelCase name.
  static func upperCamel(_ words: [String]) -> String {
    join(words, capitalizeFirst: true)
  }

  /// A Swift identifier for `name`: escaped when it is a keyword, prefixed
  /// when it starts with a digit, `value` when nothing is left.
  static func identifier(_ name: String) -> String {
    guard let first = name.first else { return "value" }
    if first.isNumber { return "_" + name }
    return keywords.contains(name) ? "`\(name)`" : name
  }

  /// `name` without the backticks ``identifier(_:)`` may add.
  static func bare(_ name: String) -> String {
    name.hasPrefix("`") ? String(name.dropFirst().dropLast()) : name
  }

  private static func join(_ words: [String], capitalizeFirst: Bool) -> String {
    var result = ""
    for (position, word) in words.enumerated() {
      let rendered = render(word, first: position == 0 && !capitalizeFirst)
      if let last = result.last, last.isNumber, rendered.first?.isNumber == true { result += "_" }
      result += rendered
    }
    return result
  }

  private static func render(_ word: String, first: Bool) -> String {
    if let compound = compounds.first(where: { $0.lowercased() == word.lowercased() }) {
      return first ? compound.lowercased() : canonicalCompound(compound)
    }
    let upper = word.uppercased()
    if acronyms.contains(upper) { return first ? word.lowercased() : upper }
    if upper.hasSuffix("S"), acronyms.contains(String(upper.dropLast())), word.last == "s" {
      return first ? word.lowercased() : String(upper.dropLast()) + "s"
    }
    if word.count > 1, word.allSatisfy({ $0.isUppercase || $0.isNumber }) { return first ? word.lowercased() : word }
    if first { return word.lowercased() }
    return word.prefix(1).uppercased() + word.dropFirst().lowercased()
  }

  /// The spelling a compound takes inside a name: `IPv6`, `OAuth`, `DynamoDB`.
  private static func canonicalCompound(_ compound: String) -> String {
    switch compound {
    case "Ipv6": "IPv6"
    case "Ipv4": "IPv4"
    case "MacOS": "macOS"
    default: compound.first?.isLowercase == true && compound != "macOS" && compound != "iOS"
      ? compound.prefix(1).uppercased() + compound.dropFirst() : compound
    }
  }
}
