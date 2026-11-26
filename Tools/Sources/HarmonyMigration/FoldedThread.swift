import HarmonyCore

/// One V1 conversation thread as V2 messages.
struct FoldedThread: Sendable {
  var messages: [MessageRecord]
  /// The last message of the branch the conversation shows, or nil.
  var leaf: String?
  /// Every attachment on the messages, in message order.
  var attachments: [AttachmentUse]
}
