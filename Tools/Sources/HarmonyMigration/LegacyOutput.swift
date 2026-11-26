/// One block of a V1 assistant message: text, reasoning or a tool call.
struct LegacyOutput: Sendable, Equatable {
  enum Kind: Sendable, Equatable { case text, reason, call }

  var kind: Kind
  /// Text or reasoning text.
  var text: String
  var signature: String
  var origin: String
  var fullReasoning: Bool
  var phase: String
  var callID: String
  var callName: String
  /// The tool call's input, as the JSON text the model produced.
  var callInput: String

  init(_ value: LegacyValue) {
    switch value.tag {
    case "Call": kind = .call
    case "Reason": kind = .reason
    default: kind = .text
    }
    if kind == .call {
      callID = value.text("id")
      callName = value.text("name")
      callInput = value.text("input")
      text = ""
      signature = ""
      origin = ""
      fullReasoning = false
      phase = ""
      return
    }
    callID = ""
    callName = ""
    callInput = ""
    text = value.text("text")
    signature = value.text("signature")
    origin = value.text("origin")
    fullReasoning = value.bool("full_reasoning")
    phase = value.text("phase")
  }
}
