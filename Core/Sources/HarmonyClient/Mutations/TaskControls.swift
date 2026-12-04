import HarmonyCore

extension HarmonyConnection {
  /// Sends one turn to this account’s Bot. A busy Bot receives steering instead.
  @discardableResult
  public nonisolated func messageBot(_ id: String, text: String, replyingTo: String? = nil,
                                     minter: Minter = .system) async throws -> String {
    let thread = BotRecord.conversationID(for: id)
    let sent = try await send(SendMessage(command: minter.id(), conversation: thread, message: minter.id(),
      parent: nil, text: text, replyTo: replyingTo, at: minter.now()))
    return sent.answered
  }

  /// Stops only the active turn. Future timers are unaffected.
  public nonisolated func stopBot(_ id: String, minter: Minter = .system) async throws -> Bool {
    let request = StopReply(command: minter.id(), conversation: BotRecord.conversationID(for: id), at: minter.now())
    return try await stop(request) == .requested
  }
}
