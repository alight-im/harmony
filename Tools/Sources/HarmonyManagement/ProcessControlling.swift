/// A signal the tool sends to harmonyd.
public enum ProcessSignal: Sendable, Equatable {
  /// Asks for a graceful shutdown (SIGTERM).
  case terminate
  /// Ends the process at once (SIGKILL).
  case kill
}

/// The platform-specific part of process management: everything that needs
/// signals or process inspection lives behind this protocol.
public protocol ProcessControlling: Sendable {
  /// Whether a process with `pid` exists.
  func isAlive(_ pid: Int32) async throws -> Bool
  /// Sends `signal` to `pid`.
  func send(_ signal: ProcessSignal, to pid: Int32) async throws
  /// The executable name of `pid`, or nil when it cannot be determined.
  func executableName(of pid: Int32) async throws -> String?
}

/// The implementation for the platform the tool runs on.
public enum PlatformProcessControl {
  /// POSIX signals where available, otherwise a control that reports the
  /// platform as unsupported.
  public static var current: any ProcessControlling {
    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android)
    PosixProcessControl()
    #else
    UnsupportedProcessControl()
    #endif
  }
}
