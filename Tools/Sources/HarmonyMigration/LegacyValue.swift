/// One field of a `LegacyValue.object`.
struct LegacyField: Sendable, Equatable {
  var name: String
  var value: LegacyValue
}

/// A value of the V1 store's text format (the C++ core's `Kten`, written as a Kira value literal).
///
/// Reading mirrors the V1 reader: a missing field, or a field of another
/// type, answers the caller's fallback instead of failing.
indirect enum LegacyValue: Sendable, Equatable {
  case null
  case bool(Bool)
  case int(Int64)
  case float(Double)
  case text(String)
  case bytes([UInt8])
  case list([LegacyValue])
  /// `Tag { name: value, … }`; the tag is empty for a bare `{ … }`.
  case object(tag: String, fields: [LegacyField])
  /// `.Name` or `.Name(payload, …)`.
  case variant(name: String, payload: [LegacyValue])

  /// An object's tag or a variant's name; empty for every other value.
  var tag: String {
    switch self {
    case .object(let tag, _): tag
    case .variant(let name, _): name
    default: ""
    }
  }

  /// The elements of a list, or the payload of a variant.
  var items: [LegacyValue] {
    switch self {
    case .list(let items): items
    case .variant(_, let payload): payload
    default: []
    }
  }

  /// The first field of an object with this name, or nil.
  func field(_ name: String) -> LegacyValue? {
    guard case .object(_, let fields) = self else { return nil }
    return fields.first { $0.name == name }?.value
  }

  /// The text field `name`, or `fallback` when it is missing or not text.
  func text(_ name: String, default fallback: String = "") -> String {
    if case .text(let text)? = field(name) { return text }
    return fallback
  }

  /// The integer field `name`, or `fallback` when it is missing or not an integer.
  func int(_ name: String, default fallback: Int64 = 0) -> Int64 {
    if case .int(let value)? = field(name) { return value }
    return fallback
  }

  /// The Boolean field `name`, or `fallback` when it is missing or not a Boolean.
  func bool(_ name: String, default fallback: Bool = false) -> Bool {
    if case .bool(let value)? = field(name) { return value }
    return fallback
  }

  /// The floating-point field `name`, or `fallback` when it is missing or not a float.
  func float(_ name: String, default fallback: Double = 0) -> Double {
    if case .float(let value)? = field(name) { return value }
    return fallback
  }

  /// Whether the object has a field `name`, of any type (a null value counts).
  func has(_ name: String) -> Bool { field(name) != nil }
}
