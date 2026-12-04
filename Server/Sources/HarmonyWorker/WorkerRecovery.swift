import HarmonyCore
import KwiftDB

/// Puts back commands whose instance stopped running them (docs/DATA.md).
enum WorkerRecovery {
  /// Requeues every running command whose lease expired, and, when
  /// `instance` is given, every one marked as that instance's (left by a crash
  /// before it started again). Fails each one's streaming reply, keeping the
  /// partial text as an earlier version of the reply: the conversation shows
  /// the message waiting for its new reply.
  static func recover(instance: String?, expiry: Int64, now: Int64, on server: SyncServer) async throws {
    try await server.call(.replyRecover, Recovery(instance: instance, expiry: expiry, now: now))
  }

  /// The leader's side of `recover`: reads and rewrites the rows. Running it
  /// twice changes nothing the second time, since the commands it found are
  /// queued by then.
  static func requeue(_ recovery: Recovery, in rows: HarmonyRows) async throws {
    let (instance, expiry, now) = (recovery.instance, recovery.expiry, recovery.now)
    let running = try await rows.all(CommandRecord.self, where: [.equals("state", CommandState.running)]
    )
    for var command in running {
      let abandoned = (instance != nil && command.instance == instance) || now - (command.lease ?? 0) > expiry
      guard abandoned, command.kind == .reply else { continue }
      let streaming = try await rows.all(MessageRecord.self,
        where: [.equals("owner", command.owner), .equals("conversation", command.conversation),
                .equals("state", DeliveryState.streaming)]
      )
      let streams = await rows.streams()
      var failed: Set<String> = []
      for var message in streaming where message.parent == command.message {
        for case .stream(let id)? in [message.textStream, message.thinkingStream] {
          let read = try await streams.read(id)
          if id == message.textStream.flatMap(Self.id) { message.text = read.content }
          if read.state == .open { try await streams.fail(id, reason: "the server stopped") }
        }
        if message.text.allSatisfy(\.isWhitespace) && message.parts.isEmpty {
          try await rows.remove(message.key)
        } else {
          message.state = .failed
          message.failure = "the server stopped while replying"
          message.textStream = nil
          message.thinkingStream = nil
          message.updated = now
          try await rows.save(message)
        }
        failed.insert(message.message)
      }
      command.state = .queued
      command.instance = nil
      command.lease = nil
      command.updated = now
      try await rows.save(command)
      if var conversation = try await rows.find(ConversationRecord.Key(owner: command.owner, conversation: command.conversation)) {
        conversation.runState = .queued
        // The failed reply stays as an earlier version; the branch on screen
        // ends at the message waiting for its new reply, so no device shows
        // a reply that failed while the conversation is queued.
        if let leaf = conversation.activeLeaf, failed.contains(leaf) { conversation.activeLeaf = command.message }
        conversation.updated = now
        try await rows.save(conversation)
      }
    }
  }

  private static func id(_ value: Value) -> String? {
    if case .stream(let id) = value { return id }
    return nil
  }
}
