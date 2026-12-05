#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One field of the JSON body of an ACS control-plane request.
/// `JSONSerialization`, which writes any value, is full Foundation's, which
/// an App's module does not link.
enum ACSBodyValue: Encodable {
  case string(String)
  case integer(Int)
  case boolean(Bool)
  case list([String])
  case strings([String: String])

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .string(let text): try container.encode(text)
    case .integer(let number): try container.encode(number)
    case .boolean(let value): try container.encode(value)
    case .list(let values): try container.encode(values)
    case .strings(let members): try container.encode(members)
    }
  }

  /// `body` as JSON with its keys in order.
  static func json(_ body: [String: ACSBodyValue]) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return try encoder.encode(body)
  }
}
