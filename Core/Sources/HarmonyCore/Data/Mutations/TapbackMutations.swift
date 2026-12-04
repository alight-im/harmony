import KwiftDB

/// `harmony-message-tapback` (docs/DATA.md, Messages).
enum TapbackMutations {
  static let save = MutationFunction(name: HarmonyMutationName.messageTapback.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(MessageTapbackSave.self, from: arguments)
    guard (0..<1_000).contains(save.bubble) else { throw FunctionFailure.refused("invalid bubble") }
    if let emoji = save.emoji {
      guard emoji.count == 1, emoji.utf8.count <= 64,
        emoji.unicodeScalars.contains(where: { $0.properties.isEmoji && !$0.isASCII })
      else { throw FunctionFailure.refused("a tapback is one emoji") }
    }
    let rows = HarmonyRows(run)
    let key = MessageRecord.Key(owner: owner, conversation: save.conversation, message: save.message)
    guard var record = try await rows.find(key), record.role != .system, record.state != .streaming else {
      throw FunctionFailure.refused("no such message to react to")
    }
    if record.blocks.isEmpty {
      // An empty block would go back to the provider as an empty turn.
      guard !record.text.isEmpty else { throw FunctionFailure.refused("no such message to react to") }
      record.blocks = [MessageBlock(kind: .text, text: record.text)]
    }
    var tapbacks = record.tapbacks.filter { $0.bubble != save.bubble }
    if let emoji = save.emoji { tapbacks.append(MessageTapback(bubble: save.bubble, emoji: emoji)) }
    record.blocks[0].tapbacks = tapbacks.isEmpty ? nil : tapbacks.sorted { $0.bubble < $1.bubble }
    // `updated` stays: the message itself did not change.
    try await rows.save(record)
    return .bool(true)
  }
}
