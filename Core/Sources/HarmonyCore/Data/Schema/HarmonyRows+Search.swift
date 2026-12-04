import KwiftDB

/// Keeps the search index (`search_terms`) in step with the messages: every
/// save and removal of a message goes through these, so the index changes in
/// the same run as the message (docs/DATA.md, Search).
extension HarmonyRows {
  /// Inserts or replaces a message and its search terms.
  public func save(_ message: MessageRecord) async throws {
    let previous = try await find(message.key)
    try await save(row: message)
    try await reindex(from: previous, to: message)
  }

  /// Deletes a message and its search terms.
  public func remove(_ key: MessageRecord.Key) async throws {
    let previous = try await find(key)
    try await remove(row: key)
    try await reindex(from: previous, to: nil)
  }

  /// Writes the terms `message` has that `previous` did not, and removes the
  /// ones it lost. A message whose text and time are unchanged writes nothing.
  public func reindex(from previous: MessageRecord?, to message: MessageRecord?) async throws {
    let old = previous.map(Self.indexed) ?? []
    let new = message.map(Self.indexed) ?? []
    let samePosition = previous.map(SearchTermRecord.position) == message.map(SearchTermRecord.position)
    if let previous {
      for term in samePosition ? old.subtracting(new) : old {
        try await remove(row: SearchTermRecord.Key(
          owner: previous.owner, term: term, position: SearchTermRecord.position(for: previous)))
      }
    }
    if let message {
      for term in samePosition ? new.subtracting(old) : new {
        try await save(row: SearchTermRecord(owner: message.owner, term: term, message: message))
      }
    }
  }

  /// The terms a message is found by: its text, for what a person or the
  /// assistant wrote. Thinking and tool output are not searched.
  static func indexed(_ message: MessageRecord) -> Set<String> {
    guard BotRecord.id(forConversation: message.conversation) == nil,
          message.role == .user || message.role == .assistant else { return [] }
    return Set(SearchTerms.terms(in: message.text))
  }
}
