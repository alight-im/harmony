/// A move migration 1 refuses: its target is already taken.
public struct KeyspaceConflict: Sendable, Equatable {
  /// Why the target cannot take the move.
  public enum Reason: String, Sendable {
    /// The target holds other bytes.
    case targetHoldsDifferentBytes = "target holds different bytes"
    /// The target is itself a legacy key that moves.
    case targetIsMoving = "target is itself moving"
  }

  /// The legacy key that would move.
  public var source: [UInt8]
  /// Where it would move.
  public var target: [UInt8]
  public var reason: Reason
}
