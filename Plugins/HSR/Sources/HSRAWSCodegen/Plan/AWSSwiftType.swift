/// A Swift type a generated member, parameter or result has.
indirect enum AWSSwiftType: Equatable, Sendable {
  case string, int, int64, double, bool, date, data
  /// A type generated for the service, nested in its namespace.
  case named(String)
  case list(AWSSwiftType)
  case map(AWSSwiftType)
  /// AWS's `[{Key, Value}]` tags, as `[String: String]`.
  case tags(AWSKeyValueSpelling)
  /// EC2-style `[{Name, Values}]` filters, as `[String: [String]]`.
  case filters

  /// The type as Swift code.
  var code: String {
    switch self {
    case .string: "String"
    case .int: "Int"
    case .int64: "Int64"
    case .double: "Double"
    case .bool: "Bool"
    // The CLI prints timestamps as ISO 8601 text.
    case .date: "String"
    // The CLI reads and prints blobs as base64 text, which crosses HSR as
    // text: Kten keeps text and bytes apart.
    case .data: "String"
    case .named(let name): name
    case .list(let element): "[\(element.code)]"
    case .map(let value): "[String: \(value.code)]"
    case .tags: "[String: String]"
    case .filters: "[String: [String]]"
    }
  }

  /// The empty value a missing collection result reads as.
  var emptyValue: String? {
    switch self {
    case .list: "[]"
    case .map, .tags, .filters: "[:]"
    default: nil
    }
  }
}

/// How a tag structure spells its two members.
enum AWSKeyValueSpelling: String, Sendable {
  /// `Key` and `Value`.
  case pascal = "AWSKeyValueSpelling.Pascal"
  /// `key` and `value`.
  case camel = "AWSKeyValueSpelling.Camel"
}
