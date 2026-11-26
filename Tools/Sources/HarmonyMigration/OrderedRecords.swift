/// Records by id where the last one wins, in the order each id first appeared
/// (V1 replaces a record in place and removes a deleted one).
struct OrderedRecords<Record> {
  private var slots: [Record?] = []
  private var positions: [String: Int] = [:]

  /// Adds the record, or replaces the one with this id.
  mutating func upsert(_ record: Record, id: String) {
    if let position = positions[id] {
      slots[position] = record
    } else {
      positions[id] = slots.count
      slots.append(record)
    }
  }

  /// Removes the record with this id, if any.
  mutating func remove(id: String) {
    guard let position = positions.removeValue(forKey: id) else { return }
    slots[position] = nil
  }

  /// The records that are left, in order.
  var values: [Record] { slots.compactMap { $0 } }
}
