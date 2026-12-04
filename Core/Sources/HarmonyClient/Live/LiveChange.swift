/// A row of a synced list as far as moving it goes: which row, and which
/// version of what it shows.
public struct LiveRow: Equatable, Sendable {
  let id: Int
  let version: Int

  public init(_ id: some Hashable, _ version: some Hashable) {
    self.id = id.hashValue
    self.version = version.hashValue
  }
}

/// How a synced snapshot reaches the screen.
public enum LiveChange: Equatable, Sendable {
  /// Nothing synced has shown yet: at once.
  case first
  /// Nothing moves: no row changed, or nobody is looking. At once.
  case same
  /// A few rows changed: each moves.
  case few
  /// More than ``manyRows`` changed: one quiet fade of the list.
  case many
  /// It came within ``window`` of the last one: it waits for the window to
  /// end, together with whatever else comes until then.
  case late
  /// Reduce Motion: a short fade.
  case reduced

  public static let manyRows = 8
  public static let window: Duration = .milliseconds(100)

  /// - Parameters:
  ///   - hasSynced: Whether a synced snapshot has shown.
  ///   - changed: How many rows differ from what shows.
  ///   - sinceLast: The time since the last snapshot showed.
  ///   - wasTapped: Whether the person just changed something here, which is
  ///     never made to wait.
  public static func decide(
    hasSynced: Bool, changed: Int, sinceLast: Duration?, wasTapped: Bool, reducesMotion: Bool, isOnScreen: Bool
  ) -> LiveChange {
    guard hasSynced else { return .first }
    guard isOnScreen else { return .same }
    if let sinceLast, sinceLast < window, !wasTapped, changed > 0 { return .late }
    guard changed > 0 else { return .same }
    if reducesMotion { return .reduced }
    return changed > manyRows ? .many : .few
  }

  /// How many rows are new, gone or changed; rows that only changed places
  /// count as one. Linear in the rows.
  public static func changed(from old: [LiveRow], to new: [LiveRow]) -> Int {
    guard old != new else { return 0 }
    var versions = Dictionary(old.map { ($0.id, $0.version) }, uniquingKeysWith: { first, _ in first })
    var count = 0
    for row in new where versions.removeValue(forKey: row.id) != row.version { count += 1 }
    return max(1, count + versions.count)
  }
}
