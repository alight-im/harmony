import Foundation

extension FileHandle {
  /// Closes the handle on a path that is already failing with `failure`, and
  /// answers the error to throw: `failure` itself, or, when the close fails
  /// as well, ``ToolError/cleanupFailed(_:after:)`` carrying both.
  func closeAfterFailure(_ failure: any Error) -> any Error {
    do {
      try close()
      return failure
    } catch {
      return ToolError.cleanupFailed("closing a file: \(error)", after: "\(failure)")
    }
  }
}
