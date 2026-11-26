/// A V1 `Project` record.
struct LegacyProject: Sendable, Equatable {
  var id: String
  var name: String
  var instructions: String
  var created: Int64
  var updated: Int64
  var archived: Bool

  init(_ record: LegacyValue) {
    id = record.text("id")
    name = record.text("name")
    instructions = record.text("instructions")
    created = record.int("created")
    updated = record.int("updated")
    archived = record.bool("archived")
  }
}
