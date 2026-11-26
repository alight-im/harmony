/// One row of the `memories` table: a fact the assistant keeps about the person.
public struct MemoryRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// The memory id.
  public var memory: String
  /// The fact, self-contained.
  public var text: String
  /// Why it is worth remembering, or empty.
  public var reason: String
  /// Where it came from: `manual`, `tool`, or the id of the conversation it was mined from.
  public var source: String
  /// `long_term`, `short_term` or `temporary`, or nil when not stated.
  public var durability: String?
  public var created: Int64

  public var id: String { memory }

  public init(owner: String, memory: String, text: String, reason: String = "", source: String = "", durability: String? = nil, created: Int64) {
    self.owner = owner
    self.memory = memory
    self.text = text
    self.reason = reason
    self.source = source
    self.durability = durability
    self.created = created
  }
}
