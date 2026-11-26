import KwiftDB

/// Something a transport reports about the session it runs.
public enum SessionEvent: Sendable {
  /// The session is open and `hello` has been sent.
  case opened
  /// The replica reported an event for a server message.
  case replica(ReplicaEvent)
  /// The session ended. A reason is present when it ended with a failure.
  case closed(reason: String?)
}

/// Carries a ``Replica``'s sync messages to a server and back, one session at a time.
///
/// ``HarmonyConnection`` owns the retry policy; a transport only runs a single
/// session. The QUIC implementation is ``QUICSyncTransport``; tests use an
/// in-process one.
public protocol SyncTransport: Sendable {
  /// Runs one session with `credentials` and returns when it ends or the
  /// calling task is cancelled.
  ///
  /// Every event of the session goes to `events`, in order, and the last one
  /// is ``SessionEvent/closed(reason:)``. `events` runs on the session's
  /// behalf and may be called while this method is suspended.
  func run(credentials: Value, events: @Sendable (SessionEvent) async -> Void) async

  /// Sends what the replica queued after its own `subscribe`, `unsubscribe`
  /// or `mutate`. Does nothing while no session is open: the next session
  /// resends everything it needs.
  func flush() async
}
