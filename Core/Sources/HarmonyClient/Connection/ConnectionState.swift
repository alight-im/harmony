/// Where a ``HarmonyConnection`` is, for a status banner or an offline badge.
public enum ConnectionState: Sendable, Equatable {
  /// ``HarmonyConnection/run()`` is not running.
  case idle
  /// Getting credentials and opening attempt number `attempt` (1 for the first
  /// attempt since the last good session).
  case connecting(attempt: Int)
  /// The server accepted the credentials; queries and mutations are live.
  case connected
  /// The last attempt ended; the next one starts after `delay`.
  case waiting(attempt: Int, delay: Duration, reason: String?)
}
