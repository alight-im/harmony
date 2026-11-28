import Foundation

/// botocore's `paginators-1.json`: which operations page and through which
/// members.
struct BotocorePaginators: Decodable, Sendable {
  struct Paginator: Decodable, Sendable {
    var inputToken: [String]
    var outputToken: [String]
    var limitKey: String?
    var resultKey: [String]
    var moreResults: String?

    private enum CodingKeys: String, CodingKey {
      case inputToken = "input_token", outputToken = "output_token", limitKey = "limit_key"
      case resultKey = "result_key", moreResults = "more_results"
    }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      inputToken = try Self.strings(container, .inputToken)
      outputToken = try Self.strings(container, .outputToken)
      resultKey = try Self.strings(container, .resultKey)
      limitKey = try container.decodeIfPresent(String.self, forKey: .limitKey)
      moreResults = try container.decodeIfPresent(String.self, forKey: .moreResults)
    }

    /// A key that is one string or a list of them.
    private static func strings(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> [String] {
      guard container.contains(key) else { return [] }
      do {
        return [try container.decode(String.self, forKey: key)]
      } catch DecodingError.typeMismatch {
        // Not one string: the key lists several.
        return try container.decode([String].self, forKey: key)
      }
    }
  }

  var pagination: [String: Paginator]
}
