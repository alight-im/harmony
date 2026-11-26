import HarmonyCore

/// Turns a V1 thread into V2 messages.
///
/// - `Tool` messages are folded into the assistant message that made the calls: each result lands on the
///   `MessagePart` of its call (`completed`, or `failed` with the V1 error), and a message that followed a
///   `Tool` message becomes a child of the assistant message instead. A call with no result is `failed`.
/// - An assistant message's `text` is its text blocks joined with a blank line, its `thinking` its reasoning
///   blocks joined the same way (nil when none), and `blocks` keeps every block in order with the reasoning
///   signature, origin, full-reasoning flag and text phase.
/// - Status: `Complete` is `sent`, `Stopped` is `cancelled`, `Failed` is `failed`, and a `Streaming` message
///   that V1 never finished is `failed` with its partial text and a `failure` that says so.
/// - The message's model is the V1 model with the conversation's provider.
enum MessageFolding {
  /// The `failure` of a message V1 left in `Streaming`.
  static let streamingFailure = "The reply was still streaming when it was migrated from V1; it was cut off."

  /// Folds `thread`, the messages of `conversation`, for `owner`.
  ///
  /// `blobs` are the names present in the store's `files/`. Dangling parents, orphan results, a leaf that is not
  /// a message and attachments whose bytes are missing go to `report`.
  ///
  /// - Throws: The error of a file key that cannot be made for an attachment present in `blobs`.
  static func fold(
    thread: [LegacyMessage],
    conversation: LegacyConversation,
    owner: String,
    blobs: Set<String>,
    report: MigrationReport
  ) async throws -> FoldedThread {
    let place = "\(owner)/conversations/\(conversation.id)"
    var byID: [String: LegacyMessage] = [:]
    for message in thread { byID[message.id] = message }

    func visibleParent(of message: LegacyMessage) -> String {
      var parent = message.parent
      var hops = 0
      while !parent.isEmpty, let found = byID[parent], found.role == .tool {
        parent = found.parent
        hops += 1
        if hops > byID.count { return "" }
      }
      return parent
    }

    var results: [String: [String: LegacyResult]] = [:]
    for message in thread where message.role == .tool {
      let target = visibleParent(of: message)
      guard let assistant = byID[target], assistant.role == .assistant else {
        await report.count("skipped.orphan-tool-messages")
        await report.issue(.skipped, "\(place)/\(message.id)", "tool message follows no assistant message; its \(message.results.count) result(s) are dropped")
        continue
      }
      for result in message.results {
        if !assistant.outputs.contains(where: { $0.kind == .call && $0.callID == result.callID }) {
          await report.count("skipped.orphan-tool-results")
          await report.issue(.skipped, "\(place)/\(message.id)", "result for call \(result.callID) matches no call of \(target)")
          continue
        }
        results[target, default: [:]][result.callID] = result
      }
    }

    var folded = FoldedThread(messages: [], leaf: nil, attachments: [])
    for message in thread where message.role != .tool {
      var parent: String? = nil
      let visible = visibleParent(of: message)
      if !visible.isEmpty {
        if byID[visible] != nil {
          parent = visible
        } else {
          await report.count("warnings.dangling-parents")
          await report.issue(.warning, "\(place)/\(message.id)", "parent \(message.parent) is not in the thread; the message becomes a root")
        }
      }
      let attachments = try await attachments(of: message, blobs: blobs, owner: owner, place: place, report: report)
      for attachment in message.attachments {
        folded.attachments.append(AttachmentUse(attachment: attachment, message: message.id, created: message.created))
      }
      folded.messages.append(
        await record(of: message, parent: parent, results: results[message.id] ?? [:], attachments: attachments, conversation: conversation, owner: owner))
    }

    if !conversation.leaf.isEmpty {
      if let leaf = byID[conversation.leaf] {
        let resolved = leaf.role == .tool ? visibleParent(of: leaf) : leaf.id
        folded.leaf = byID[resolved] == nil ? nil : resolved
      } else {
        await report.count("warnings.leaf-not-found")
        await report.issue(.warning, place, "leaf \(conversation.leaf) is not a message of the thread; activeLeaf is left empty")
      }
    }
    return folded
  }

  private static func attachments(of message: LegacyMessage, blobs: Set<String>, owner: String, place: String, report: MigrationReport) async throws -> [AttachmentRecord] {
    var records: [AttachmentRecord] = []
    for attachment in message.attachments {
      var location: String?
      if LegacyID.isValid(attachment.id), blobs.contains(attachment.id) {
        location = try FileKey.file(owner: owner, file: attachment.id).text
      } else {
        await report.count("warnings.attachment-bytes-missing")
        await report.issue(.warning, "\(place)/\(message.id)", "attachment \(attachment.id) (\(attachment.filename)) has no bytes in files/; its location is empty")
      }
      records.append(
        AttachmentRecord(
          attachment: attachment.id,
          kind: attachment.mime.hasPrefix("image/") ? .image : .file,
          filename: attachment.filename,
          mimeType: attachment.mime,
          size: Int(attachment.size),
          location: location
        ))
    }
    return records
  }

  private static func record(
    of message: LegacyMessage,
    parent: String?,
    results: [String: LegacyResult],
    attachments: [AttachmentRecord],
    conversation: LegacyConversation,
    owner: String
  ) async -> MessageRecord {
    let role: MessageRole = message.role == .assistant ? .assistant : message.role == .system ? .system : .user
    var text = message.content
    var thinking: String?
    var parts: [MessagePart] = []
    var blocks: [MessageBlock] = []
    if message.role == .assistant {
      var texts: [String] = []
      var reasons: [String] = []
      for output in message.outputs {
        switch output.kind {
        case .text:
          texts.append(output.text)
          blocks.append(MessageBlock(kind: .text, text: output.text, phase: nonEmpty(output.phase)))
        case .reason:
          reasons.append(output.text)
          blocks.append(
            MessageBlock(
              kind: .reasoning, text: output.text, signature: nonEmpty(output.signature), origin: nonEmpty(output.origin),
              fullReasoning: output.fullReasoning))
        case .call:
          blocks.append(MessageBlock(kind: .call, call: output.callID))
          parts.append(part(of: output, result: results[output.callID]))
        }
      }
      text = texts.joined(separator: "\n\n")
      if message.outputs.isEmpty, !message.content.isEmpty {
        // A legacy assistant message that kept its text in `content`.
        text = message.content
        blocks = [MessageBlock(kind: .text, text: message.content)]
      }
      thinking = reasons.isEmpty ? nil : reasons.joined(separator: "\n\n")
    }
    let state: DeliveryState
    var failure: String?
    switch message.status {
    case .complete: state = .sent
    case .stopped: state = .cancelled
    case .failed: state = .failed
    case .streaming:
      state = .failed
      failure = streamingFailure
    }
    return MessageRecord(
      owner: owner,
      conversation: conversation.id,
      message: message.id,
      parent: parent,
      role: role,
      text: text,
      thinking: thinking,
      parts: parts,
      blocks: blocks,
      attachments: attachments,
      state: state,
      failure: failure,
      model: role == .assistant && !message.model.isEmpty ? ModelRoute(provider: conversation.provider, model: message.model) : nil,
      created: message.created,
      updated: message.created
    )
  }

  private static func part(of call: LegacyOutput, result: LegacyResult?) -> MessagePart {
    guard let result else {
      return MessagePart(call: call.callID, tool: call.callName, input: call.callInput, state: .failed)
    }
    return MessagePart(
      call: call.callID,
      tool: call.callName,
      input: call.callInput,
      output: nonEmpty(result.output),
      error: nonEmpty(result.error),
      state: result.failed ? .failed : .completed
    )
  }

  private static func nonEmpty(_ text: String) -> String? { text.isEmpty ? nil : text }
}
