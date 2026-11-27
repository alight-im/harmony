extension MessageRecord {
  /// The reply's blocks with what has streamed since they were last written
  /// (docs/DATA.md, Message blocks).
  ///
  /// While a reply streams, the worker writes `blocks` each time a block
  /// opens; text and thinking keep arriving in `text` and `thinking`, which
  /// are the streams' content. The text and thinking beyond what the blocks
  /// hold belong at the end: the part of the kind the last block is goes
  /// into that block, and the other kind follows as a new block. A message
  /// that is not streaming already holds all of it, so its blocks are
  /// answered as they are.
  public var streamedBlocks: [MessageBlock] {
    guard state == .streaming else { return blocks }
    return Self.blocks(blocks, streamedText: text, streamedThinking: thinking ?? "")
  }

  /// `blocks` completed with the text and thinking beyond what they hold, as
  /// ``streamedBlocks`` describes.
  ///
  /// The blocks' texts of one kind, joined without a separator, are where
  /// the stream of that kind starts, since both are written from the same
  /// deltas; lengths are counted in UTF-8 so that deltas split anywhere
  /// still add up.
  public static func blocks(
    _ blocks: [MessageBlock], streamedText text: String, streamedThinking thinking: String
  ) -> [MessageBlock] {
    var result = blocks
    let textTail = tail(of: text, beyond: blocks, kind: .text)
    let thinkingTail = tail(of: thinking, beyond: blocks, kind: .reasoning)
    let order: [(MessageBlockKind, String)] =
      blocks.last?.kind == .text
      ? [(.text, textTail), (.reasoning, thinkingTail)]
      : [(.reasoning, thinkingTail), (.text, textTail)]
    for (kind, tail) in order where !tail.isEmpty {
      if let last = result.indices.last, result[last].kind == kind {
        result[last].text = (result[last].text ?? "") + tail
      } else {
        result.append(MessageBlock(kind: kind, text: tail))
      }
    }
    return result
  }

  /// What of `streamed` comes after the texts of the `kind` blocks.
  private static func tail(of streamed: String, beyond blocks: [MessageBlock], kind: MessageBlockKind) -> String {
    let held = blocks.lazy.filter { $0.kind == kind }.map { $0.text?.utf8.count ?? 0 }.reduce(0, +)
    let bytes = streamed.utf8
    guard bytes.count > held else { return "" }
    return String(decoding: bytes.dropFirst(held), as: UTF8.self)
  }
}
