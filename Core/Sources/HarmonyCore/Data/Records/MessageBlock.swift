/// What one block of an assistant message is.
public enum MessageBlockKind: String, Codable, Sendable {
  /// Answer text.
  case text
  /// The model's reasoning.
  case reasoning
  /// A tool call; the call itself is the message's `MessagePart` named by `call`.
  case call
}

/// One block of a message, in the order the model produced it.
///
/// `text` and `thinking` on the message are the display copies (the text
/// blocks, and the reasoning blocks, each joined with a blank line); the
/// blocks keep what a provider needs when the conversation is sent back to it:
/// the reasoning signature, where it came from, whether it is full reasoning,
/// the text phase, and the interleaving of text, reasoning and tool calls.
public struct MessageBlock: Codable, Sendable, Equatable {
  public var kind: MessageBlockKind
  /// The original turn referenced by a user text block, resolved by the server.
  public var quote: MessageQuote?
  /// The person's emoji on the message, kept on its first block.
  public var tapbacks: [MessageTapback]?
  /// The block's text, for `text` and `reasoning`.
  public var text: String?
  /// The Responses API phase of a `text` block, such as `commentary` or `final_answer`.
  public var phase: String?
  /// The provider's proof for a `reasoning` block, handed back with it.
  public var signature: String?
  /// Where a `reasoning` block came from: `responses` when it came through the
  /// Responses API, whose signature only that API takes back.
  public var origin: String?
  /// For `reasoning`: the text is full reasoning, not a summary that cannot stand in
  /// for a signed provider item when another model receives the history.
  public var fullReasoning: Bool?
  /// For `call`: the `MessagePart.call` this block stands for.
  public var call: String?

  public init(
    kind: MessageBlockKind,
    text: String? = nil,
    phase: String? = nil,
    signature: String? = nil,
    origin: String? = nil,
    fullReasoning: Bool? = nil,
    call: String? = nil
  ) {
    self.kind = kind
    self.text = text
    self.phase = phase
    self.signature = signature
    self.origin = origin
    self.fullReasoning = fullReasoning
    self.call = call
  }
}
