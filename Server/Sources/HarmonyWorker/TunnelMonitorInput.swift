import Kten

/// The arguments of the tunnel's `run_monitor_script`: a Swift script run in
/// the background as a monitor, and the longest it may run (docs/DATA.md,
/// Monitor scripts).
struct TunnelMonitorInput: KtenSchemaProviding {
  /// Swift source, as `run_script` takes it.
  var script: String
  /// The most seconds the monitor may run: required, at most
  /// ``TunnelCallInput/longestTimeout``.
  var maxSeconds: Int64

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("script", schema: .string),
      KtenField("maxSeconds", schema: .integer),
    ])
  }
}

/// The arguments of the tunnel's `patch_and_run_monitor_script`: exact edits
/// to this conversation's previous monitor script, which then runs again as
/// a monitor (docs/DATA.md, Monitor scripts).
struct TunnelPatchAndRunMonitorInput: KtenSchemaProviding {
  var patches: [TunnelPatchAndRunInput.Edit]
  var maxSeconds: Int64

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("patches", schema: .array(TunnelPatchAndRunInput.editSchema)),
      KtenField("maxSeconds", schema: .integer),
    ])
  }
}
