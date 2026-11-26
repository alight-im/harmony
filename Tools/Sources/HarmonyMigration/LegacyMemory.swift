/// A V1 `Memory` record: a fact kept about the person.
struct LegacyMemory: Sendable, Equatable {
  var id: String
  var text: String
  var reason: String
  var source: String
  var durability: String
  var created: Int64
  /// True for the legacy `status: .Rejected` memories, which V1 drops on load.
  var rejected: Bool

  init(_ record: LegacyValue) {
    id = record.text("id")
    text = record.text("text")
    reason = record.text("reason")
    source = record.text("source")
    durability = record.text("durability")
    created = record.int("created")
    rejected = record.field("status")?.tag == "Rejected"
  }
}
