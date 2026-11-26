import Kten

/// The arguments of `search_memories`.
struct SearchMemoriesInput: KtenSchemaProviding {
  var query: String
  /// How many results to give, 1 to 25; 8 when nil.
  var limit: Int?

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("query", schema: .string),
      KtenField("limit", schema: .optional(.integer), required: false),
    ])
  }
}
