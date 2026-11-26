import Foundation

/// Runs external programs with structured concurrency: output arrives as an
/// `AsyncSequence` of lines, and waiting never blocks a thread.
public enum ProcessRunner {
  /// Runs `command` to completion, passing each line of its combined standard
  /// output and error to `onLine`, and returns its exit status.
  ///
  /// With `inheritsTerminal` the program uses the caller's terminal and
  /// `onLine` is never called.
  @discardableResult
  public static func run(_ command: Command, onLine: (String) -> Void = { _ in }) async throws -> Int32 {
    let process = try makeProcess(command)
    do {
      if command.inheritsTerminal {
        try process.run()
      } else {
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        // The child holds its own copy; closing ours lets reading end at EOF.
        try pipe.fileHandleForWriting.close()
        var tail = ""
        for await chunk in chunks(of: pipe.fileHandleForReading) {
          var parts = (tail + String(decoding: chunk, as: UTF8.self)).components(separatedBy: .newlines)
          tail = parts.removeLast()
          for line in parts { onLine(line) }
        }
        if !tail.isEmpty { onLine(tail) }
      }
      while process.isRunning {
        try await Task.sleep(for: .milliseconds(25))
      }
    } catch {
      if process.isRunning { process.terminate() }
      throw error
    }
    return process.terminationStatus
  }

  /// Runs `command` and returns its output lines; throws when it fails.
  public static func output(of command: Command) async throws -> [String] {
    var lines: [String] = []
    let status = try await run(command) { lines.append($0) }
    guard status == 0 else { throw ToolError.commandFailed(command: command.display, status: status) }
    return lines
  }

  /// Starts `command` detached from this process, appending its output to
  /// `log`, and returns its pid without waiting.
  public static func startDetached(_ command: Command, log: URL) throws -> Int32 {
    let process = try makeProcess(command)
    if !FileManager.default.fileExists(atPath: log.path) {
      FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
    }
    let output = try FileHandle(forWritingTo: log)
    try output.seekToEnd()
    process.standardOutput = output
    process.standardError = output
    process.standardInput = FileHandle.nullDevice
    try process.run()
    try output.close()
    return process.processIdentifier
  }

  private static func makeProcess(_ command: Command) throws -> Process {
    guard let executable = ExecutableLocator.find(command.executable) else {
      throw ToolError.programMissing(name: command.executable, hint: "")
    }
    let process = Process()
    process.executableURL = executable
    process.arguments = command.arguments
    process.currentDirectoryURL = command.directory
    process.environment = ProcessInfo.processInfo.environment.merging(command.environment) { $1 }
    return process
  }
}
