#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android)
import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#endif

/// Process control with POSIX `kill(2)` and `ps(1)`, for Darwin and Linux.
public struct PosixProcessControl: ProcessControlling {
  /// Creates the control.
  public init() {}

  public func isAlive(_ pid: Int32) async throws -> Bool {
    pid > 0 && (kill(pid, 0) == 0 || errno == EPERM)
  }

  public func send(_ signal: ProcessSignal, to pid: Int32) async throws {
    let number = signal == .terminate ? SIGTERM : SIGKILL
    guard kill(pid, number) == 0 || errno == ESRCH else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EPERM)
    }
  }

  public func executableName(of pid: Int32) async throws -> String? {
    let command = Command(executable: "ps", arguments: ["-o", "comm=", "-p", String(pid)])
    let lines: [String]
    do {
      lines = try await ProcessRunner.output(of: command)
    } catch ToolError.commandFailed {
      // `ps` exits non-zero when no process has this pid: there is no name.
      return nil
    }
    guard let name = lines.first?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
    return URL(fileURLWithPath: name).lastPathComponent
  }
}
#endif
