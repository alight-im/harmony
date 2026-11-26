import Kten

/// The arguments of `web_search`.
struct WebSearchInput: KtenSchemaProviding {
  /// What the model wants to find out, in one self-contained sentence.
  var objective: String?
  /// Keyword queries, three of 3 to 6 words each.
  var searchQueries: [String]?
  /// `basic` (fast, the default) or `advanced` (deeper).
  var mode: String?

  enum CodingKeys: String, CodingKey {
    case objective
    case searchQueries = "search_queries"
    case mode
  }

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("objective", schema: .optional(.string), required: false),
      KtenField("search_queries", schema: .optional(.array(.string)), required: false),
      KtenField("mode", schema: .optional(.enumeration(["basic", "advanced"])), required: false),
    ])
  }
}
