/// A V1 `Conversation` record (the index entry; the messages are in the thread file).
struct LegacyConversation: Sendable, Equatable {
  var id: String
  var project: String
  var title: String
  var provider: String
  var model: String
  var reasoning: String
  var leaf: String
  var created: Int64
  var updated: Int64
  var readAt: Int64
  var lastReplyAt: Int64
  var pinnedAt: Int64
  var archivedAt: Int64

  init(_ record: LegacyValue) {
    id = record.text("id")
    project = record.text("project")
    title = record.text("title")
    provider = record.text("provider")
    model = record.text("model")
    reasoning = record.text("reasoning")
    leaf = record.text("leaf")
    created = record.int("created")
    updated = record.int("updated")
    readAt = record.int("read_at")
    lastReplyAt = record.int("last_reply_at")
    pinnedAt = record.int("pinned_at")
    archivedAt = record.int("archived_at")
  }
}
