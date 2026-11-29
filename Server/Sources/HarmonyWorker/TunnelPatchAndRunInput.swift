import Kten

/// The arguments of the tunnel's `patch_and_run_script`: exact edits to
/// this conversation's previous script, which then runs again. It never
/// edits the Work folder's files; scripts do that through HSR
/// (`StringReplace`, or `apply_patch_v4a` for GPT models).
struct TunnelPatchAndRunInput: KtenSchemaProviding {
  var patches: [Edit]
  var timeout: Int64?

  struct Edit: Codable, Sendable, Equatable {
    var find: String
    var replace: String
    var expectedOccurrences: Int64?
  }

  private static let editSchema = KtenSchema.object(fields: [
    KtenField("find", schema: .string),
    KtenField("replace", schema: .string),
    KtenField("expectedOccurrences", schema: .optional(.integer), required: false),
  ])

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("patches", schema: .array(editSchema)),
      KtenField("timeout", schema: .optional(.integer), required: false),
    ])
  }
}
