import Foundation

/// Makes the ids and times a mutation needs.
///
/// Rows are named by ids the app makes (lowercase UUID text) and a mutation
/// never reads the clock, so both come from here and tests can fix them.
public struct Minter: Sendable {
  private let makeID: @Sendable () -> String
  private let readNow: @Sendable () -> Int64

  /// Creates a minter from an id source and a clock in milliseconds since 1970.
  public init(id: @escaping @Sendable () -> String, now: @escaping @Sendable () -> Int64) {
    makeID = id
    readNow = now
  }

  /// Random lowercase UUIDs and the system clock.
  public static let system = Minter(
    id: { UUID().uuidString.lowercased() },
    now: { Int64(Date.now.timeIntervalSince1970 * 1000) }
  )

  /// A fresh id.
  public func id() -> String { makeID() }

  /// The current time, in milliseconds since 1970.
  public func now() -> Int64 { readNow() }
}
