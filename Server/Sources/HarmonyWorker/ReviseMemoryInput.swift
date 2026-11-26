import Kten

/// The arguments of `revise_memory`.
struct ReviseMemoryInput: KtenSchemaProviding {
  /// Independent corrections or removals, in the order the person gave them.
  var corrections: [String]

  static var ktenSchema: KtenSchema {
    .object(fields: [KtenField("corrections", schema: .array(.string))])
  }
}
