#if os(macOS) || os(Linux)
import Foundation
import HarmonyCore
import HarmonyHSR

/// Runs one experimental bash-mode command on this computer, for a `bash`
/// tunnel call (docs/BASH_MODE.md, The `bash` tool).
///
/// The command runs with `/bin/bash -c` as the user the agent runs as, in the
/// call's Work folder, with the person's login environment (HSRLoginEnvironment) and standard input
/// closed. Standard output and error are one stream, read while the process
/// runs so it can never block on a full pipe.
enum TunnelBashCommand {
  /// The aggregate stdout/stderr capture cap required by the specification.
  static let maximumOutputBytes = 262_144
  /// The answer on a computer without `/bin/bash`. It is a normal result,
  /// not a failure.
  static let unavailableResult = "bash is not available on this computer."

  /// How a command ended, and what it wrote.
  struct Result: Sendable {
    /// `exit <code>`, or the line naming what stopped the command.
    var firstLine: String
    /// The combined output captured, at most ``maximumOutputBytes``.
    var output: String

    /// The text the call answers: the first line, then the output, cut as
    /// tunnel call output is.
    var answer: String { TunnelCallRecord.clipped(firstLine + "\n" + output) }
  }

  /// The bounded combined output collected while a command runs.
  private actor Capture {
    private var bytes = Data()
    private var total = 0

    /// Appends output at most to the capture cap, and answers the part kept.
    func append(_ data: Data) -> Data {
      total += data.count
      let room = max(0, maximumOutputBytes - bytes.count)
      let captured = data.prefix(room)
      bytes.append(contentsOf: captured)
      return Data(captured)
    }

    /// Whether output past the capture cap has arrived.
    func isLimited() -> Bool { total > maximumOutputBytes }

    /// The captured output as text, replacing incomplete UTF-8 at chunk edges.
    func text() -> String { String(decoding: bytes, as: UTF8.self) }
  }

  /// Whether this computer has the required shell.
  static var isAvailable: Bool {
    FileManager.default.isExecutableFile(atPath: "/bin/bash")
  }

  /// Runs `command` through `/bin/bash -c` in `directory`, handing each
  /// captured chunk of the combined output to `output` as it comes.
  /// Cancellation, the timeout and the capture cap terminate the process.
  ///
  /// - Throws: `CancellationError` when the task is cancelled; any other
  ///   failure ends up in the result's first line.
  static func run(
    _ command: String, in directory: URL, timeout: Int64, output: @escaping @Sendable (Data) -> Void
  ) async throws -> Result {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/bash")
    process.arguments = ["-c", command]
    process.currentDirectoryURL = directory
    // The person's login environment, not the launch agent's bare one, so a
    // command runs as in their terminal (HSRLoginEnvironment).
    process.environment = HSRLoginEnvironment.values
    let outputPipe = Pipe()
    process.standardOutput = outputPipe
    process.standardError = outputPipe
    process.standardInput = FileHandle.nullDevice

    do {
      try process.run()
    } catch {
      return Result(firstLine: "could not start bash: \(error.localizedDescription)", output: "")
    }
    do {
      // The child holds its own copy; closing ours lets reading end at EOF.
      try outputPipe.fileHandleForWriting.close()
    } catch {
      process.terminate()
      throw error
    }

    let capture = Capture()
    let reading = outputPipe.fileHandleForReading
    let (chunks, received) = AsyncStream.makeStream(of: Data.self, bufferingPolicy: .unbounded)
    read(reading, into: received)
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          try await captureOutput(chunks, into: capture, output: output)
        }
        defer { group.cancelAll() }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(timeout)
        var timedOut = false
        var outputLimited = false
        var cancelled = false
        // A child that inherited the output (`sleep 3 &`) would keep the
        // pipe open past the shell: once the command is stopped, reading
        // ends without waiting for its end of file. The handle itself
        // closes when the pipe is released, never under a running handler.
        func stop() {
          process.terminate()
          reading.readabilityHandler = nil
          received.finish()
        }
        while process.isRunning {
          if Task.isCancelled {
            cancelled = true
            stop()
          }
          if !timedOut, clock.now >= deadline {
            timedOut = true
            stop()
          }
          if !outputLimited, await capture.isLimited() {
            outputLimited = true
            stop()
          }
          do {
            try await Task.sleep(for: .milliseconds(25))
          } catch is CancellationError {
            cancelled = true
            stop()
          }
        }
        try await group.waitForAll()
        if !outputLimited { outputLimited = await capture.isLimited() }

        if cancelled || Task.isCancelled { throw CancellationError() }
        let firstLine: String
        if outputLimited {
          firstLine = "output limit reached (\(maximumOutputBytes) bytes); command stopped"
        } else if timedOut {
          firstLine = "timed out after \(timeout) seconds"
        } else {
          firstLine = "exit \(process.terminationStatus)"
        }
        return Result(firstLine: firstLine, output: await capture.text())
      }
    } onCancel: {
      process.terminate()
    }
  }

  /// Feeds the readable end of a pipe into `received` as data chunks,
  /// finishing it at EOF. Foundation's `FileHandle` byte stream is
  /// unavailable on some platforms, so this uses its readability handler,
  /// the exact API it offers.
  private static func read(_ handle: FileHandle, into received: AsyncStream<Data>.Continuation) {
    handle.readabilityHandler = { handle in
      let data = handle.availableData
      if data.isEmpty {
        handle.readabilityHandler = nil
        received.finish()
      } else {
        received.yield(data)
      }
    }
  }

  /// Captures the combined output stream until EOF, always draining it so a
  /// chatty command cannot block on a full pipe after the capture cap.
  private static func captureOutput(
    _ chunks: AsyncStream<Data>, into capture: Capture, output: @Sendable (Data) -> Void
  ) async throws {
    for await chunk in chunks {
      let kept = await capture.append(chunk)
      if !kept.isEmpty { output(kept) }
      if Task.isCancelled { throw CancellationError() }
    }
  }
}
#endif
