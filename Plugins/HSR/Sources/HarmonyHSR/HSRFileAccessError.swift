#if !os(WASI)
  import Foundation

  /// A host-side search or find could not list a folder or read a file: the
  /// system call that failed, the path, and the system's own message.
  struct HSRFileAccessError: Error, Equatable, Sendable, LocalizedError {
    /// What was being done, such as `opening the folder`.
    let operation: String
    /// The absolute path it was done to.
    let path: String
    /// The system's description of the failure, such as `Permission denied`.
    let reason: String

    var errorDescription: String? {
      "Failed \(operation) \(path): \(reason)"
    }
  }
#endif
