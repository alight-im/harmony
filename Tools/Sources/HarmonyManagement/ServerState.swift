/// Whether harmonyd is running, from its pid file and a process check.
public enum ServerState: Sendable, Equatable {
  /// A harmonyd process is alive.
  case running(pid: Int32)
  /// No pid file.
  case stopped
  /// A pid file names a process that is gone or is not harmonyd.
  case stale(pid: Int32)

  /// The pid when running.
  public var pid: Int32? {
    if case .running(let pid) = self { pid } else { nil }
  }
}
