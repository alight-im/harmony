/// A V1 `Page` record: a page of a project.
struct LegacyPage: Sendable, Equatable {
  var id: String
  var project: String
  var parent: String
  var title: String
  var icon: String
  var section: String
  /// The page's blocks as JSON array text; V1 stores it as text and so does V2.
  var blocks: String
  var order: Double
  var created: Int64
  var updated: Int64

  init(_ record: LegacyValue) {
    id = record.text("id")
    project = record.text("project")
    parent = record.text("parent")
    title = record.text("title")
    icon = record.text("icon")
    section = record.text("section")
    blocks = record.text("blocks", default: "[]")
    order = record.float("order")
    created = record.int("created")
    updated = record.int("updated")
  }
}
