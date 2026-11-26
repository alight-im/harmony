/// Counts the taps on a failed reply's notice, so `.task(id:)` runs each
/// retry or dismissal without storing a task.
struct ReplyFailureRequests: Equatable {
  /// Taps on Retry.
  var retries = 0
  /// Taps on Dismiss.
  var dismissals = 0
}
