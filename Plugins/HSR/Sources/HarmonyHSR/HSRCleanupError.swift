#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Cleaning up after a failure failed too: both are reported, the original
/// failure first, so neither is lost.
struct HSRCleanupError: Error, Equatable, LocalizedError {
  /// What the cleanup was doing, and why it failed.
  let cleanupFailure: String
  /// The failure that was already being thrown when the cleanup ran.
  let originalFailure: String

  var errorDescription: String? {
    "\(originalFailure) (cleaning up failed too: \(cleanupFailure))"
  }
}

enum HSRCleanup {
  /// Runs `cleanup` on a path that is already failing with `failure`, and
  /// answers the error to throw: `failure` itself, or, when the cleanup fails
  /// as well, an ``HSRCleanupError`` that carries both.
  ///
  /// - Parameters:
  ///   - failure: The error the caller is about to throw.
  ///   - what: Names the cleanup, for the message when it fails.
  ///   - cleanup: The cleanup to run.
  static func error(after failure: any Error, doing what: String, _ cleanup: () throws -> Void) -> any Error {
    do {
      try cleanup()
      return failure
    } catch {
      return HSRCleanupError(cleanupFailure: "\(what): \(error)", originalFailure: "\(failure)")
    }
  }
}
