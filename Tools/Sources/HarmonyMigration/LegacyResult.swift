/// A tool's result in a V1 `Tool` message.
struct LegacyResult: Sendable, Equatable {
  var callID: String
  var name: String
  var output: String
  var error: String
  var failed: Bool

  init(_ value: LegacyValue) {
    callID = value.text("call_id")
    name = value.text("name")
    output = value.text("output")
    error = value.text("error")
    failed = value.bool("failed")
  }
}
