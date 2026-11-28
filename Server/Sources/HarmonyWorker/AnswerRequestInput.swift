import Kten

/// The arguments of the librarian's `answer_request` tool: its answer to a
/// Work script's request (docs/DATA.md, Asking the librarian).
struct AnswerRequestInput: KtenSchemaProviding {
  /// One excerpt backing the answer.
  struct Mention: Codable, Sendable {
    /// The page's id, `profile` or `work-profile`.
    var page: String
    /// The exact text copied from it.
    var text: String
  }

  var summary: String
  var mentions: [Mention]

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("summary", schema: .string),
      KtenField("mentions", schema: .array(.object(fields: [
        KtenField("page", schema: .string),
        KtenField("text", schema: .string),
      ]))),
    ])
  }
}
