/// Where a tunnel call stands (docs/DATA.md, Tunnel).
public enum TunnelCallState: String, Codable, Sendable {
  /// Waiting for the computer to take it.
  case queued
  /// The computer is running it.
  case running
  /// The computer answered.
  case done
  /// The reply stopped, or the call ran out of time; the computer stops it.
  case cancelled

  /// Whether nothing more happens to the call.
  public var isFinal: Bool { self == .done || self == .cancelled }
}
