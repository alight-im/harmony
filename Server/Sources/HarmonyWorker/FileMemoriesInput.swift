import Kten

/// The arguments of the librarian's `file_memories` tool: what one exchange
/// adds to memory.
struct FileMemoriesInput: KtenSchemaProviding {
  /// One durable fact about the person.
  struct Fact: Codable, Sendable {
    var content: String
    var reason: String?
  }

  /// Notes for one memory page.
  struct PageNote: Codable, Sendable {
    var id: String
    var title: String
    var summary: String
    var details: String
  }

  var facts: [Fact]
  var pages: [PageNote]

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("facts", schema: .array(.object(fields: [
        KtenField("content", schema: .string),
        KtenField("reason", schema: .optional(.string), required: false),
      ]))),
      KtenField("pages", schema: .array(.object(fields: [
        KtenField("id", schema: .string),
        KtenField("title", schema: .string),
        KtenField("summary", schema: .string),
        KtenField("details", schema: .string),
      ]))),
    ])
  }
}
