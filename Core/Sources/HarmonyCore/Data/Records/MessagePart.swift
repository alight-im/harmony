import Kten

/// Where a tool call is.
public enum ToolCallState: String, Codable, Sendable {
  case running
  case completed
  case failed
}

/// One tool call inside an assistant message, and its result once known.
public struct MessagePart: Codable, Sendable, Equatable, Identifiable {
  /// The provider's tool call id.
  public var call: String
  public var tool: String
  /// The call's arguments, as text for display.
  public var input: String
  /// The arguments one by one, as text (``ToolCallText``); nil on calls
  /// stored before they were kept.
  public var fields: [ToolCallField]?
  /// What the model said the call does, in a few words.
  public var purpose: String?
  public var output: String?
  public var error: String?
  public var state: ToolCallState
  /// Set when the part is not a tool call but an event the reply took
  /// (docs/DATA.md, Conversation events): `call` is then the event's id and
  /// `tool` is ``MessagePart/eventTool``.
  public var event: ConversationEvent?
  /// The lists the call showed the person (PLUGIN_ARCHITECTURE.md, Showing
  /// results); nil when it showed none.
  public var shown: [ShownList]?

  public var id: String { call }

  /// The text of the first argument in `names` that the call has, read from
  /// ``fields``; nil when it has none of them, or when the call was stored
  /// before fields were kept.
  public func field(_ names: String...) -> String? {
    guard let fields else { return nil }
    for name in names {
      if let field = fields.first(where: { $0.name == name }) { return field.value }
    }
    return nil
  }

  /// The `tool` of an event's part, which apps that predate events show as
  /// a finished call.
  public static let eventTool = "event"

  /// The part showing `event` in a reply or a `system` message.
  public init(event: ConversationEvent) {
    self.init(call: event.event, tool: Self.eventTool, input: "", output: event.text, state: .completed)
    self.event = event
  }

  public init(
    call: String, tool: String, input: String, fields: [ToolCallField]? = nil, purpose: String? = nil,
    output: String? = nil, error: String? = nil, state: ToolCallState
  ) {
    self.call = call
    self.tool = tool
    self.input = input
    self.fields = fields
    self.purpose = purpose
    self.output = output
    self.error = error
    self.state = state
  }
}
