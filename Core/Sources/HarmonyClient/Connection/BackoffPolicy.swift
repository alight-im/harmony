import Foundation

/// How long to wait before reconnecting: exponential growth up to a cap, with
/// jitter so many clients do not retry in step.
public struct BackoffPolicy: Sendable, Equatable {
  /// The wait before the first retry.
  public var initial: Duration
  /// The longest wait.
  public var maximum: Duration
  /// Growth per failed attempt.
  public var multiplier: Double

  public init(initial: Duration = .seconds(1), maximum: Duration = .seconds(60), multiplier: Double = 2) {
    self.initial = initial
    self.maximum = maximum
    self.multiplier = multiplier
  }

  /// The wait after `attempt` consecutive failures (1 for the first).
  ///
  /// The capped exponential delay is cut by up to half: `jitter` 0 gives half
  /// of it and 1 gives all of it ("equal jitter").
  ///
  /// - Parameter jitter: A value in 0...1; values outside are clamped.
  public func delay(afterAttempt attempt: Int, jitter: Double) -> Duration {
    let growth = pow(multiplier, Double(min(max(attempt, 1) - 1, 30)))
    let capped = min(initial * growth, maximum)
    let fraction = 0.5 + 0.5 * min(max(jitter, 0), 1)
    return capped * fraction
  }
}
