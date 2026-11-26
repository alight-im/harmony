import Kten

/// The arguments of the tunnel's `run_script`.
struct TunnelScriptInput: KtenSchemaProviding {
  /// Swift source to compile without optimizations and run locally in WASM.
  var script: String
  /// Execution limit in seconds, 600 by default and at most 1800.
  var timeout: Int64?

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("script", schema: .string),
      KtenField("timeout", schema: .optional(.integer), required: false),
    ])
  }
}
