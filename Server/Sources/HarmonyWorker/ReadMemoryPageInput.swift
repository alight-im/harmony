import Kten

/// The arguments of `read_memory_page`.
struct ReadMemoryPageInput: KtenSchemaProviding {
  /// The page id, as the index lists it.
  var id: String

  static var ktenSchema: KtenSchema {
    .object(fields: [KtenField("id", schema: .string)])
  }
}
