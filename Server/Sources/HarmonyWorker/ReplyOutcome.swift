/// How a reply's stream ended and what is left to settle it: the text still
/// gathered in its writer, the conversation to name and the exchange to mine.
struct ReplyOutcome: Sendable {
  var ending: ReplyEnding
  var writer: ReplyStreamWriter
  var naming: ConversationTitler.Job?
  var mining: MemoryJob?
}
