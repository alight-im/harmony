import Foundation
import HarmonyCore

/// Runs one experimental bash-mode command on the machine running harmonyd
/// (docs/BASH_MODE.md).
enum BashCommand {
  /// The aggregate stdout/stderr capture cap required by the specification.
  static let maximumOutputBytes = 262_144
  /// Bytes gathered before one progress update; output remains exact in the result.
  private static let progressChunkBytes = 4_096

  struct Result: Sendable {
    var firstLine: String
    var output: String
  }

  /// The bounded combined output collected while a command runs.
  private actor Capture {
    private var bytes = Data()
    private var pending = Data()
    private var total = 0
    private var limited = false

    /// Appends output at most to the capture cap, holding what has not been reported yet.
    func append(_ data: Data) {
      total += data.count
      guard !limited else { return }
      let room = max(0, maximumOutputBytes - bytes.count)
      let captured = data.prefix(room)
      if !captured.isEmpty {
        bytes.append(contentsOf: captured)
        pending.append(contentsOf: captured)
      }
      if total > maximumOutputBytes { limited = true }
    }

    /// Takes the captured output no progress event has carried yet.
    func takeProgress() -> String? {
      guard !pending.isEmpty else { return nil }
      let text = String(decoding: pending, as: UTF8.self)
      pending.removeAll(keepingCapacity: true)
      return text
    }

    /// Whether output past the capture cap has arrived.
    func isLimited() -> Bool { limited }

    /// The captured output as text, replacing incomplete UTF-8 at chunk edges.
    func text() -> String { String(decoding: bytes, as: UTF8.self) }
  }

  /// Whether this server has the required shell.
  static var available: Bool {
    FileManager.default.isExecutableFile(atPath: "/bin/bash")
  }

  /// Runs `command` through `/bin/bash -c`, combining stdout and stderr
  /// incrementally. Cancellation and timeout terminate the process.
  static func run(command: String, timeout: Int, progress: AgentToolProgress) async throws -> Result {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = ["-c", command]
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
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          try await captureOutput(chunks(of: outputPipe.fileHandleForReading), capture: capture)
        }
        defer { group.cancelAll() }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(timeout)
        var timedOut = false
        var outputLimited = false
        var cancelled = false
        var outputClosed = false
        func closeOutputAfterStop() {
          guard !outputClosed else { return }
          outputClosed = true
          do {
            try outputPipe.fileHandleForReading.close()
          } catch {
            progress("\n[could not close command output: \(error.localizedDescription)]\n")
          }
        }
        while process.isRunning {
          if Task.isCancelled {
            cancelled = true
            process.terminate()
            closeOutputAfterStop()
          }
          if !timedOut, clock.now >= deadline {
            timedOut = true
            process.terminate()
            closeOutputAfterStop()
          }
          if !outputLimited, await capture.isLimited() {
            outputLimited = true
            process.terminate()
            closeOutputAfterStop()
          }
          if let chunk = await capture.takeProgress() { progress(chunk) }
          do {
            try await Task.sleep(for: .milliseconds(25))
          } catch is CancellationError {
            cancelled = true
            process.terminate()
            closeOutputAfterStop()
          }
        }
        try await group.waitForAll()
        if !outputLimited { outputLimited = await capture.isLimited() }
        while let chunk = await capture.takeProgress() { progress(chunk) }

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

  /// The readable end of a pipe as data chunks, ending at EOF. Foundation's
  /// `FileHandle` byte stream is unavailable on some platforms.
  private static func chunks(of handle: FileHandle) -> AsyncStream<Data> {
    AsyncStream(Data.self, bufferingPolicy: .unbounded) { continuation in
      handle.readabilityHandler = { handle in
        let data = handle.availableData
        if data.isEmpty {
          handle.readabilityHandler = nil
          continuation.finish()
        } else {
          continuation.yield(data)
        }
      }
    }
  }

  /// Captures the combined output stream until EOF, always draining it so a
  /// chatty command cannot block on a full pipe after the capture cap.
  private static func captureOutput(
    _ chunks: AsyncStream<Data>,
    capture: Capture
  ) async throws {
    var buffer = Data()
    buffer.reserveCapacity(progressChunkBytes)
    for await chunk in chunks {
      buffer.append(chunk)
      if buffer.count >= progressChunkBytes {
        await capture.append(buffer)
        buffer.removeAll(keepingCapacity: true)
      }
      if Task.isCancelled { throw CancellationError() }
    }
    if !buffer.isEmpty { await capture.append(buffer) }
  }
}
