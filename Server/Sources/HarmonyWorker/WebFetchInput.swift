import Kten

/// The arguments of `web_fetch`.
struct WebFetchInput: KtenSchemaProviding {
  /// The pages to read, as http or https URLs, at most ten.
  var urls: [String]
  /// What the model is looking for; with it, only the relevant parts come back.
  var objective: String?
  /// Whole pages as Markdown instead of the relevant parts.
  var fullContent: Bool?

  enum CodingKeys: String, CodingKey {
    case urls
    case objective
    case fullContent = "full_content"
  }

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("urls", schema: .array(.string)),
      KtenField("objective", schema: .optional(.string), required: false),
      KtenField("full_content", schema: .optional(.boolean), required: false),
    ])
  }
}
