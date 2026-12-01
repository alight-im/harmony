import AI

/// Defines bounded exponential retries for temporary model-service failures.
public struct AgentRetryPolicy: Sendable {
  /// Total network attempts, including the first request.
  public var maximumAttempts: Int

  /// Delay before the first retry, in seconds.
  public var initialDelaySeconds: Int

  /// Maximum delay between retries, in seconds.
  public var maximumDelaySeconds: Int

  /// Additional HTTP statuses eligible for retry.
  public var retryableStatusCodes: Set<Int>

  /// Creates a retry policy with exponential backoff.
  public init(
    maximumAttempts: Int = 7,
    initialDelaySeconds: Int = 2,
    maximumDelaySeconds: Int = 60,
    retryableStatusCodes: Set<Int> = [408, 409, 425, 429]
  ) {
    self.maximumAttempts = max(1, maximumAttempts)
    self.initialDelaySeconds = max(0, initialDelaySeconds)
    self.maximumDelaySeconds = max(self.initialDelaySeconds, maximumDelaySeconds)
    self.retryableStatusCodes = retryableStatusCodes
  }

  /// Reports whether a failure that retrying did not cure should move the
  /// reply to the next model: a bad request would fail the same way again.
  public func shouldFailOver(_ error: AI.AIError) -> Bool {
    switch error {
    case .transport, .noRoute:
      return true
    case .status(let status):
      return ![400, 413, 422].contains(status)
    case .service(let failure):
      return ![400, 413, 422].contains(failure.status)
    case .unsupportedCapability, .unsupportedInputModality, .invalidEndpoint, .malformed, .truncated:
      return false
    }
  }

  /// Whether `failure` is a login's answer that it is out of usage.
  static func isOutOfUsage(_ failure: AI.ServiceFailure) -> Bool {
    failure.status == 429 && failure.kind == "model_login"
  }

  /// Returns the backoff interval following a failed attempt.
  public func delaySeconds(after attempt: Int) -> Int {
    let multiplier = 1 << min(max(0, attempt - 1), 20)
    return min(maximumDelaySeconds, initialDelaySeconds * multiplier)
  }

  /// Reports whether a failed SDK request may succeed when tried again.
  public func shouldRetry(_ error: AI.AIError) -> Bool {
    switch error {
    case .transport:
      return true
    case .status(let status):
      return retryableStatusCodes.contains(status) || (500..<600).contains(status)
    case .service(let failure):
      // An account out of usage stays out for hours: retrying only waits.
      if Self.isOutOfUsage(failure) { return false }
      return retryableStatusCodes.contains(failure.status) || (500..<600).contains(failure.status)
    case .noRoute, .unsupportedCapability, .unsupportedInputModality, .invalidEndpoint,
      .malformed, .truncated:
      return false
    }
  }
}
