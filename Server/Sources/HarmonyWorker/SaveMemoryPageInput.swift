import Kten

/// The arguments of `save_memory_page`.
struct SaveMemoryPageInput: KtenSchemaProviding {
  /// A kebab-case id; derived from the title when nil.
  var id: String?
  var title: String
  /// One line on what the page holds.
  var summary: String
  /// The full page, in Markdown.
  var content: String

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("id", schema: .optional(.string), required: false),
      KtenField("title", schema: .string),
      KtenField("summary", schema: .string),
      KtenField("content", schema: .string),
    ])
  }
}
