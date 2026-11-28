/// One full-screen world in the shell's horizontal strip.
enum BrowserStripItem: Hashable, Sendable {
  /// The exactly-one AI space.
  case ai
  /// One synced browser space.
  case space(String)

  /// A stable id for scroll identity.
  var id: String {
    switch self {
    case .ai: "ai"
    case .space(let id): "space-\(id)"
    }
  }

  /// The browser space id, or nil for the AI space.
  var browserSpace: String? {
    guard case .space(let id) = self else { return nil }
    return id
  }
}

/// Ordering of the lateral strip: browser spaces before and after the one AI space.
enum BrowserStripOrdering {
  /// The strip's items. Negative-order spaces sit before AI, positive-order
  /// spaces after it; order zero is treated as after AI because AI itself is
  /// the strip's zero point.
  static func items(spaces: [BrowserSpaceRecord]) -> [BrowserStripItem] {
    let ordered = spaces.sorted { left, right in
      if left.order != right.order { return left.order < right.order }
      if left.created != right.created { return left.created < right.created }
      return left.space < right.space
    }
    return ordered.filter { $0.order < 0 }.map { .space($0.space) }
      + [.ai]
      + ordered.filter { $0.order >= 0 }.map { .space($0.space) }
  }

  /// Moves `space` one world left or right through the strip, across the AI
  /// boundary when it reaches it, and rewrites the spaces' relative orders.
  ///
  /// AI remains the zero point: every space before it takes a negative order
  /// and every space after it a positive one.
  static func moving(
    _ space: String,
    in spaces: [BrowserSpaceRecord],
    direction: HorizontalDirection
  ) -> [BrowserSpaceRecord] {
    let items = items(spaces: spaces)
    guard let from = items.firstIndex(of: .space(space)) else { return spaces }
    let offset = direction == .leading ? -1 : 1
    let to = from + offset
    guard items.indices.contains(to) else { return spaces }
    var moved = items
    moved.swapAt(from, to)
    guard let aiIndex = moved.firstIndex(of: .ai) else { return spaces }

    var orderByID: [String: Int] = [:]
    for (index, item) in moved.enumerated() {
      guard let id = item.browserSpace else { continue }
      orderByID[id] = index < aiIndex ? index - aiIndex : index - aiIndex + 1
    }
    return spaces.map { record in
      var record = record
      record.order = orderByID[record.space] ?? record.order
      return record
    }
  }
}

/// A horizontal movement direction, independent of layout direction.
enum HorizontalDirection {
  case leading
  case trailing
}
