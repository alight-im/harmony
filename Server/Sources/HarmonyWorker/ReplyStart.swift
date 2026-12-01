import HarmonyCore
import KwiftDB

/// What a worker knows once it has claimed a `reply` command. It is the
/// answer of `harmony-reply-claim` and an argument of the later steps.
struct ReplyStart: Codable, Sendable {
  let command: CommandRecord
  /// The new assistant message's id, which is also its transcript's id.
  let reply: String
  /// The user message being answered.
  let userText: String
  /// The files the user message carries.
  let attachments: [AttachmentRecord]
  /// The assistant message the user message follows, whose transcript the
  /// reply continues; nil at the start of a conversation. `system` messages
  /// between them hold no transcript and are passed over.
  let base: String?
  /// The events of the `system` message the reply answers, which start its
  /// turn in place of the person's text; nil when it answers a person
  /// (docs/DATA.md, Conversation events).
  var events: [ConversationEvent]? = nil
  let textStream: String
  let thinkingStream: String
}

extension ReplyStart {
  /// The key of the assistant message this reply streams into.
  var replyKey: MessageRecord.Key {
    MessageRecord.Key(owner: command.owner, conversation: command.conversation, message: reply)
  }

  /// The key of the conversation this reply belongs to.
  var conversationKey: ConversationRecord.Key {
    ConversationRecord.Key(owner: command.owner, conversation: command.conversation)
  }
}

/// How a reply ended.
enum ReplyEnding: Sendable {
  /// The model answered. `text` is its final answer, used only when nothing
  /// streamed.
  /// `charge` is what it costs its account; nil charges nothing.
  case completed(text: String?, usage: MessageUsage?, model: ModelRoute?, charge: AccountCharge?)
  /// The reply failed; the text streamed so far is kept.
  case failed(String)
  /// The user stopped it; the text streamed so far is kept.
  case cancelled
}
