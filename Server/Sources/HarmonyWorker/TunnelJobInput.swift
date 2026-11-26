import Kten

/// The arguments of `wait_script` (docs/DATA.md, Background jobs).
struct TunnelJobWaitInput: KtenSchemaProviding {
  /// The job, as `run_script` named it.
  var job: String
  /// How long to wait for it to end, 15 by default, 1 to 120.
  var seconds: Int64?

  static var ktenSchema: KtenSchema {
    .object(fields: [
      KtenField("job", schema: .string),
      KtenField("seconds", schema: .optional(.integer), required: false),
    ])
  }
}

/// The arguments of `stop_script` (docs/DATA.md, Background jobs).
struct TunnelJobStopInput: KtenSchemaProviding {
  /// The job, as `run_script` named it.
  var job: String

  static var ktenSchema: KtenSchema {
    .object(fields: [KtenField("job", schema: .string)])
  }
}
