/// Process control for platforms without POSIX signals (Windows): every call
/// fails with a clear error instead of misbehaving.
public struct UnsupportedProcessControl: ProcessControlling {
  /// Creates the control.
  public init() {}

  public func isAlive(_ pid: Int32) async throws -> Bool { throw Self.unsupported }
  public func send(_ signal: ProcessSignal, to pid: Int32) async throws { throw Self.unsupported }
  public func executableName(of pid: Int32) async throws -> String? { throw Self.unsupported }

  private static var unsupported: ToolError {
    .unsupportedPlatform("Starting and stopping harmonyd")
  }
}
