/// Bounded, insertion-ordered memoization for disposable rendering work.
/// Cache keys can be whole streaming responses. Charge for the key too,
/// and evict before retaining the next value. Reads never scan the cache.
@MainActor
final class RenderingCache<Key: Hashable, Value> {
  private let budget: Int
  private var entries: [Key: (value: Value, cost: Int)] = [:]
  private var slots: [Key?]
  private var head = 0
  private(set) var cost = 0

  init(count: Int, bytes: Int) {
    precondition(count > 0 && bytes > 0)
    slots = Array(repeating: nil, count: count)
    budget = bytes
  }

  subscript(key: Key) -> Value? { entries[key]?.value }

  /// A key describes immutable content. Concurrent decodes may finish twice.
  func insert(_ value: Value, for key: Key, cost: Int) {
    guard cost > 0, cost <= budget, entries[key] == nil else { return }
    while entries.count == slots.count || self.cost > budget - cost {
      if let oldest = slots[head], let removed = entries.removeValue(forKey: oldest) {
        self.cost -= removed.cost
      }
      slots[head] = nil
      head = (head + 1) % slots.count
    }
    slots[(head + entries.count) % slots.count] = key
    entries[key] = (value, cost)
    self.cost += cost
  }

  func removeAll() {
    entries.removeAll()
    slots = Array(repeating: nil, count: slots.count)
    head = 0
    cost = 0
  }
}
