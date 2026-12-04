import Foundation
import Logging

extension Task where Success == Never, Failure == Never {
  /// Sleeps for `duration` and answers whether it ran out.
  ///
  /// `Task.sleep` throws `CancellationError` and nothing else, so a false
  /// answer means the task was cancelled while it slept. A view's timed work
  /// (a toast, a copied checkmark, an animation step) stops when its task is
  /// cancelled, and that is the expected end, not a failure to report.
  ///
  /// - Parameter duration: How long to sleep.
  /// - Returns: True when the whole duration passed, false when cancelled.
  @discardableResult
  static func sleepUnlessCancelled(for duration: Duration) async -> Bool {
    do {
      try await sleep(for: duration)
      return true
    } catch is CancellationError {
      return false
    } catch {
      Logger(label: "harmony.sleep").error("sleep stopped early", metadata: ["error": "\(error)"])
      return false
    }
  }
}
