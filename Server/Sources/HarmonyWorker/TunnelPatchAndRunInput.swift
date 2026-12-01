import Kten

/// The arguments of the tunnel's `patch_and_run_script`.
struct TunnelPatchAndRunInput: KtenSchemaProviding {
  var script: String
  var patches: [Replacement]
  var timeout: Int64?

  struct Replacement: Codable, Sendable, Equatable {
    var path: String
    var find: String
    var replace: String
    var expectedOccurrences: Int64?
  }

  private static let replacementSchema = KtenSchema.object(fields: [
    KtenField("path", schema: .string),
    KtenField("find", schema: .string),
    KtenField("replace", schema: .string),
    KtenField("expectedOccurrences", schema: .optional(.integer), required: false),
  ])

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("script", schema: .string),
      KtenField("patches", schema: .array(replacementSchema)),
      KtenField("timeout", schema: .optional(.integer), required: false),
    ])
  }
}
