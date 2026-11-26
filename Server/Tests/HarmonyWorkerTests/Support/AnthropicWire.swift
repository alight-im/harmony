/// The server-sent events of an Anthropic messages stream, as scripted wire
/// bodies. Each function is one event, so a script can pause between them.
enum AnthropicWire {
  /// Opens the message; `inputTokens` is what the prompt cost.
  static func start(inputTokens: Int) -> WireStep {
    event("message_start", #"{"message":{"model":"claude-test","usage":{"input_tokens":\#(inputTokens)}}}"#)
  }

  static func openText(_ index: Int) -> WireStep {
    event("content_block_start", #"{"index":\#(index),"content_block":{"type":"text","text":""}}"#)
  }

  static func text(_ index: Int, _ text: String) -> WireStep {
    event("content_block_delta", #"{"index":\#(index),"delta":{"type":"text_delta","text":"\#(text)"}}"#)
  }

  static func openThinking(_ index: Int) -> WireStep {
    event("content_block_start", #"{"index":\#(index),"content_block":{"type":"thinking","thinking":""}}"#)
  }

  static func thinking(_ index: Int, _ text: String) -> WireStep {
    event("content_block_delta", #"{"index":\#(index),"delta":{"type":"thinking_delta","thinking":"\#(text)"}}"#)
  }

  /// Opens a tool call; its arguments follow through `toolInput`.
  static func openTool(_ index: Int, id: String, name: String) -> WireStep {
    event("content_block_start", #"{"index":\#(index),"content_block":{"type":"tool_use","id":"\#(id)","name":"\#(name)"}}"#)
  }

  /// A piece of a tool call's arguments; `argument` is a field name and value.
  static func toolInput(_ index: Int, field: String, value: String) -> WireStep {
    let json = #"{\"\#(field)\":\"\#(value)\"}"#
    return event("content_block_delta", #"{"index":\#(index),"delta":{"type":"input_json_delta","partial_json":"\#(json)"}}"#)
  }

  /// The whole input of a tool call with several string fields, in order.
  static func toolInput(_ index: Int, fields: KeyValuePairs<String, String>) -> WireStep {
    let pairs = fields.map { #"\"\#($0.key)\":\"\#($0.value)\""# }.joined(separator: ",")
    let json = "{" + pairs + "}"
    return event("content_block_delta", #"{"index":\#(index),"delta":{"type":"input_json_delta","partial_json":"\#(json)"}}"#)
  }

  static func close(_ index: Int) -> WireStep {
    event("content_block_stop", #"{"index":\#(index)}"#)
  }

  /// The stop reason and the output tokens, then the end of the message.
  static func finish(reason: String = "end_turn", outputTokens: Int) -> [WireStep] {
    [
      event("message_delta", #"{"delta":{"stop_reason":"\#(reason)"},"usage":{"output_tokens":\#(outputTokens)}}"#),
      event("message_stop", "{}"),
    ]
  }

  /// A whole answer: one text block.
  static func answer(_ text: String, inputTokens: Int = 3, outputTokens: Int = 2) -> [WireStep] {
    [start(inputTokens: inputTokens), openText(0), self.text(0, text), close(0)]
      + finish(outputTokens: outputTokens)
  }

  /// The body of an error answer.
  static func failure(type: String, message: String) -> String {
    #"{"type":"error","error":{"type":"\#(type)","message":"\#(message)"}}"#
  }

  private static func event(_ name: String, _ data: String) -> WireStep {
    .event("event: \(name)\ndata: \(data)\n\n")
  }
}
