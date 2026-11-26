import Testing

/// Waiting for a condition with a deadline, never for a fixed time.
enum Eventually {
  /// The condition did not hold before the deadline.
  struct TimedOut: Error, CustomStringConvertible {
    let waitingFor: String
    var description: String { "timed out waiting for \(waitingFor)" }
  }

  /// Polls `condition` every `interval` until it holds.
  ///
  /// - Throws: `TimedOut` when `deadline` passes first.
  static func until(
    _ waitingFor: String,
    deadline: Duration = .seconds(30),
    interval: Duration = .milliseconds(10),
    _ condition: () async throws -> Bool
  ) async throws {
    let clock = ContinuousClock()
    let limit = clock.now.advanced(by: deadline)
    while try await !condition() {
      guard clock.now < limit else { throw TimedOut(waitingFor: waitingFor) }
      try await clock.sleep(for: interval)
    }
  }
}
