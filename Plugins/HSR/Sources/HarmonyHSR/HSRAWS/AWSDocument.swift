// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// A free-form JSON document some AWS operations take or answer.
public indirect enum AWSDocument: Codable, Sendable, Hashable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([AWSDocument])
  case object([String: AWSDocument])

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
      return
    }
    do {
      self = .bool(try container.decode(Bool.self))
    } catch DecodingError.typeMismatch {
      do {
        self = .number(try container.decode(Double.self))
      } catch DecodingError.typeMismatch {
        do {
          self = .string(try container.decode(String.self))
        } catch DecodingError.typeMismatch {
          do {
            self = .array(try container.decode([AWSDocument].self))
          } catch DecodingError.typeMismatch {
            // The one form left: an object.
            self = .object(try container.decode([String: AWSDocument].self))
          }
        }
      }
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
