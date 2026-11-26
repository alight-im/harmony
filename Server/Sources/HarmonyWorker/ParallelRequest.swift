/// One request to Parallel's search or extract endpoint. Only the fields a
/// request uses are set; the rest are left out of the body.
struct ParallelRequest: Encodable, Sendable {
  struct Settings: Encodable, Sendable {
    var fullContent: Bool

    enum CodingKeys: String, CodingKey { case fullContent = "full_content" }
  }

  var objective: String?
  var searchQueries: [String]?
  var mode: String?
  var urls: [String]?
  var maxCharsTotal: Int
  var clientModel: String
  var advancedSettings: Settings?

  enum CodingKeys: String, CodingKey {
    case objective, mode, urls
    case searchQueries = "search_queries"
    case maxCharsTotal = "max_chars_total"
    case clientModel = "client_model"
    case advancedSettings = "advanced_settings"
  }
}
