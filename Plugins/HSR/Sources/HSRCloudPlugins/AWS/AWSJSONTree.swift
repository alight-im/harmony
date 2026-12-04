#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import Kten

/// A Kten value tree read from, or written as, the AWS CLI's JSON: the one
/// place an AWS call changes encoding. HSR carries a call's input and
/// output as Kten (``HarmonyHSR/HSRWire``); the CLI reads its input and
/// prints its output as JSON, AWS's own format.
///
/// Integers read as signed integers and other numbers as floating point, so
/// a script decodes them as `Int` or `Double` alike. Bytes are written as
/// base64 text, the way the CLI reads blobs.
struct AWSJSONTree: Codable {
  /// The tree.
  var value: KtenValue

  /// The tree `value`, to write as JSON.
  init(_ value: KtenValue) { self.value = value }

  /// Reads any JSON value.
  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      value = .null
    } else if let bool = try Self.ifMatching({ try container.decode(Bool.self) }) {
      value = .bool(bool)
    } else if let number = try Self.ifMatching({ try container.decode(Double.self) }) {
      value = try Self.number(number, in: container)
    } else if let text = try Self.ifMatching({ try container.decode(String.self) }) {
      value = .string(text)
    } else if let elements = try Self.ifMatching({ try container.decode([AWSJSONTree].self) }) {
      value = .array(elements.map(\.value))
    } else {
      value = .object(try container.decode([String: AWSJSONTree].self).mapValues(\.value))
    }
  }

  /// A JSON number: a signed integer when it is whole, read exactly past
  /// what a `Double` holds; floating point otherwise.
  private static func number(_ number: Double, in container: any SingleValueDecodingContainer) throws -> KtenValue {
    guard number.rounded(.towardZero) == number, abs(number) < 9.2e18 else { return .floating(number) }
    guard abs(number) >= 9_007_199_254_740_992 else { return .signed(Int64(number)) }
    return try ifMatching({ try container.decode(Int64.self) }).map(KtenValue.signed) ?? .floating(number)
  }

  /// `decode`'s value, or nil when the JSON is another kind of value (or a
  /// number that does not fit); any other failure is thrown.
  private static func ifMatching<Value>(_ decode: () throws -> Value) throws -> Value? {
    do {
      return try decode()
    } catch DecodingError.typeMismatch {
      return nil
    } catch DecodingError.dataCorrupted {
      return nil
    }
  }

  /// Writes the tree as JSON.
  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch value {
    case .null: try container.encodeNil()
    case .bool(let bool): try container.encode(bool)
    case .signed(let integer): try container.encode(integer)
    case .unsigned(let integer): try container.encode(integer)
    case .floating(let number): try container.encode(number)
    case .string(let text): try container.encode(text)
    case .bytes(let bytes): try container.encode(Data(bytes).base64EncodedString())
    case .array(let elements): try container.encode(elements.map(AWSJSONTree.init))
    case .object(let members): try container.encode(members.mapValues(AWSJSONTree.init))
    }
  }
}
