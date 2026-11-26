import Kten

/// The arguments of `remember`.
struct RememberInput: KtenSchemaProviding {
  /// One self-contained durable fact.
  var content: String
  /// Why it is worth remembering.
  var reason: String?
  /// `long_term`, `short_term` or `temporary`.
  var durability: String?

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("content", schema: .string),
      KtenField("reason", schema: .optional(.string), required: false),
      KtenField("durability", schema: .optional(.enumeration(["long_term", "short_term", "temporary"])), required: false),
    ])
  }
}
