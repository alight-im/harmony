/// One of a plan's spend windows as the account stands in it. It holds when
/// the window opened rather than whether it is open, so reading it needs the
/// time: queries never read the clock.
public struct AccountWindow: Codable, Sendable, Equatable {
  /// Spend allowed in the window after `boost`, in micro-dollars; negative
  /// means no limit.
  public var limit: Int64
  /// Spend counted since `start`.
  public var used: Int64
  /// When the window opened (ms), or 0 when none was.
  public var start: Int64
  /// How long a window lasts (ms).
  public var length: Int64

  public init(limit: Int64, used: Int64, start: Int64, length: Int64) {
    self.limit = limit
    self.used = used
    self.start = start
    self.length = length
  }

  /// Whether a window is open at `now`.
  public func isOpen(at now: Int64) -> Bool { start > 0 && now < start + length }

  /// Spend that counts at `now`: nothing once the window closed.
  public func used(at now: Int64) -> Int64 { isOpen(at: now) ? used : 0 }

  /// When the open window closes; nil when none is open at `now`.
  public func resets(at now: Int64) -> Int64? { isOpen(at: now) ? start + length : nil }

  /// The share of the limit used at `now`, 0 to 1 and over; nil when there
  /// is no limit.
  public func fraction(at now: Int64) -> Double? {
    guard limit >= 0 else { return nil }
    let used = used(at: now)
    guard limit > 0 else { return used > 0 ? 1 : 0 }
    return Double(used) / Double(limit)
  }

  /// Whether a Harmony-served reply would be refused at `now`.
  public func isSpent(at now: Int64) -> Bool { limit >= 0 && used(at: now) >= limit }
}
