import KwiftDB

/// Who wrote a message.
public enum MessageRole: String, Codable, Sendable {
  case user
  case assistant
  case system
}

/// Where a message is in its life.
public enum DeliveryState: String, Codable, Sendable {
  /// The assistant is still writing it; its text is in durable streams.
  case streaming
  /// Complete.
  case sent
  /// The reply failed; `failure` says why and the partial text is kept.
  case failed
  /// The user stopped the reply; the partial text is kept.
  case cancelled
}

/// One row of the `messages` table.
///
/// Messages form a tree through `parent`: an edited user message or a retried
/// reply is a sibling of the message it replaces, and the conversation's
/// `activeLeaf` picks the branch shown.
public struct MessageRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  public var conversation: String
  /// The message id, a lowercase UUID.
  public var message: String
  /// The message this one answers or follows, or nil for the first message.
  public var parent: String?
  public var role: MessageRole
  public var text: String
  public var thinking: String?
  /// Tool calls and their results, in order.
  public var parts: [MessagePart]
  /// The blocks of an assistant message in the order the model produced them
  /// (`MessageBlock`), keeping what a provider needs to take the history back.
  public var blocks: [MessageBlock]
  public var attachments: [AttachmentRecord]
  public var state: DeliveryState
  public var failure: String?
  /// The model that actually answered, for assistant messages.
  public var model: ModelRoute?
  public var usage: MessageUsage?
  /// While `state` is `streaming`, the stream holding the text so far.
  public var textStream: Value?
  /// While `state` is `streaming`, the stream holding the thinking so far.
  public var thinkingStream: Value?
  public var created: Int64
  public var updated: Int64

  public var id: String { message }

  public init(
    owner: String,
    conversation: String,
    message: String,
    parent: String?,
    role: MessageRole,
    text: String,
    thinking: String? = nil,
    parts: [MessagePart] = [],
    blocks: [MessageBlock] = [],
    attachments: [AttachmentRecord] = [],
    state: DeliveryState,
    failure: String? = nil,
    model: ModelRoute? = nil,
    usage: MessageUsage? = nil,
    textStream: Value? = nil,
    thinkingStream: Value? = nil,
    created: Int64,
    updated: Int64
  ) {
    self.owner = owner
    self.conversation = conversation
    self.message = message
    self.parent = parent
    self.role = role
    self.text = text
    self.thinking = thinking
    self.parts = parts
    self.blocks = blocks
    self.attachments = attachments
    self.state = state
    self.failure = failure
    self.model = model
    self.usage = usage
    self.textStream = textStream
    self.thinkingStream = thinkingStream
    self.created = created
    self.updated = updated
  }
}

/// Token counts for one assistant message.
public struct MessageUsage: Codable, Sendable, Equatable {
  public var input: Int
  public var output: Int
  public var cachedInput: Int
  public var reasoning: Int

  public init(input: Int, output: Int, cachedInput: Int = 0, reasoning: Int = 0) {
    self.input = input
    self.output = output
    self.cachedInput = cachedInput
    self.reasoning = reasoning
  }
}
