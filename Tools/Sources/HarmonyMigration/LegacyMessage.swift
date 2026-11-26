/// A V1 `Message` record as stored in a conversation's thread file.
struct LegacyMessage: Sendable, Equatable {
  var id: String
  /// Empty for the first message of a conversation.
  var parent: String
  var model: String
  var created: Int64
  var status: LegacyStatus
  var role: LegacyRole
  var content: String
  var outputs: [LegacyOutput]
  var results: [LegacyResult]
  var attachments: [LegacyAttachment]

  init(_ record: LegacyValue) {
    id = record.text("id")
    parent = record.text("parent")
    model = record.text("model")
    created = record.int("created")
    status = LegacyStatus(record.field("status"))
    role = LegacyRole(record.field("role"))
    content = record.text("content")
    outputs = (record.field("outputs")?.items ?? []).map(LegacyOutput.init)
    results = (record.field("results")?.items ?? []).map(LegacyResult.init)
    attachments = (record.field("attachments")?.items ?? []).map(LegacyAttachment.init)
  }
}
