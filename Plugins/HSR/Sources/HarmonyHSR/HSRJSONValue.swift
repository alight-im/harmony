// HSR script SDK: part of the HarmonyHSR module every Work script imports.

/// Any JSON value, for an App's data whose shape is open (an AWS document):
/// decodes whatever JSON it is given and encodes it back unchanged.
public indirect enum HSRJSONValue: Codable, Sendable, Hashable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([HSRJSONValue])
  case object([String: HSRJSONValue])

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try Self.ifMatching({ try container.decode(Bool.self) }) {
      self = .bool(value)
    } else if let value = try Self.ifMatching({ try container.decode(Double.self) }) {
      self = .number(value)
    } else if let value = try Self.ifMatching({ try container.decode(String.self) }) {
      self = .string(value)
    } else if let value = try Self.ifMatching({ try container.decode([HSRJSONValue].self) }) {
      self = .array(value)
    } else {
      self = .object(try container.decode([String: HSRJSONValue].self))
    }
  }

  /// `decode`'s value, or nil when the JSON is another kind of value; any
  /// other failure is thrown.
  private static func ifMatching<Value>(_ decode: () throws -> Value) throws -> Value? {
    do {
      return try decode()
    } catch DecodingError.typeMismatch {
      return nil
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .null: try container.encodeNil()
    case .bool(let value): try container.encode(value)
    case .number(let value): try container.encode(value)
    case .string(let value): try container.encode(value)
    case .array(let value): try container.encode(value)
    case .object(let value): try container.encode(value)
    }
  }
}
