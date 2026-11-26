import Kten

/// The arguments of the GPT-only V4A patch tool.
struct TunnelApplyPatchInput: KtenSchemaProviding {
  var patch: String

  static var ktenSchema: KtenSchema {
    .object(fields: [KtenField("patch", schema: .string)])
  }
}
