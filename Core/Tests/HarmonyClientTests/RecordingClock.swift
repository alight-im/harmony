/// A clock whose sleeps return at once and are recorded, so reconnection tests
/// run instantly and can check the delays asked for.
struct RecordingClock: Clock {
  struct Instant: InstantProtocol {
    var offset: Duration
    func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
    func duration(to other: Instant) -> Duration { other.offset - offset }
    static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
  }

  /// The delays asked for, in order.
  actor Log {
    private(set) var delays: [Duration] = []
    func record(_ delay: Duration) { delays.append(delay) }
  }

  let log = Log()
  var now: Instant { Instant(offset: .zero) }
  var minimumResolution: Duration { .nanoseconds(1) }

  func sleep(until deadline: Instant, tolerance: Duration?) async throws {
    await log.record(deadline.offset)
    try Task.checkCancellation()
    await Task.yield()
  }
}
