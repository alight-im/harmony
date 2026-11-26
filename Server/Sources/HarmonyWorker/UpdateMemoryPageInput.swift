import Kten

/// The arguments of the librarian's `update_memory_page`.
struct UpdateMemoryPageInput: KtenSchemaProviding {
  /// A kebab-case id; a missing page with this id is created.
  var id: String
  /// Required when creating a page; omitted when an existing title should stay.
  var title: String?
  /// Required when creating a page; omitted when an existing summary should stay.
  var summary: String?
  /// The full page, in Markdown.
  var content: String

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("id", schema: .string),
      KtenField("title", schema: .optional(.string), required: false),
      KtenField("summary", schema: .optional(.string), required: false),
      KtenField("content", schema: .string),
    ])
  }
}
