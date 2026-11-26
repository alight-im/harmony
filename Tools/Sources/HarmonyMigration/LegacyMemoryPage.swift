/// A V1 `MemoryPage` record.
struct LegacyMemoryPage: Sendable, Equatable {
  var id: String
  var title: String
  var summary: String
  var content: String
  var created: Int64
  var updated: Int64

  init(_ record: LegacyValue) {
    id = record.text("id")
    title = record.text("title")
    summary = record.text("summary")
    content = record.text("content")
    created = record.int("created")
    updated = record.int("updated")
  }
}
