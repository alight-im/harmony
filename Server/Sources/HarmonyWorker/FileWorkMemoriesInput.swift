import Kten

/// The arguments of the librarian's `file_work_memories` tool: what one Work
/// exchange adds to Work memory, and the mentions it is worth in the main
/// memory (docs/DATA.md, Work memory).
struct FileWorkMemoriesInput: KtenSchemaProviding {
  /// Short facts for the work profile.
  var facts: [FileMemoriesInput.Fact]
  /// Small notes for work pages.
  var pages: [FileMemoriesInput.PageNote]
  /// One-line mentions for the main profile, when the exchange matters
  /// outside Work too.
  var chat: [FileMemoriesInput.Fact]

  static var ktenSchema: KtenSchema {
    let fact = KtenSchema.object(fields: [
      KtenField("content", schema: .string),
      KtenField("reason", schema: .optional(.string), required: false),
    ])
    return .object(fields: [
      KtenField("facts", schema: .array(fact)),
      KtenField("pages", schema: .array(.object(fields: [
        KtenField("id", schema: .string),
        KtenField("title", schema: .string),
        KtenField("summary", schema: .string),
        KtenField("details", schema: .string),
      ]))),
      KtenField("chat", schema: .array(fact)),
    ])
  }
}
