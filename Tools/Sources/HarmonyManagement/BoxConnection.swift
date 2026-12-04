import Foundation

/// A box reached by plain ssh over NetBird (`ssh` to a peer name, never a
/// raw address or Tailscale; Harmony CLI spec, Server). It was written for
/// the Lightsail box harmonyd used to run on, which no longer exists:
/// production harmonyd runs on ACS as `harmony-eu`, which this cannot reach.
///
/// Every call has a timeout and its own standard input (empty unless given),
/// so a remote command can never wait on a terminal.
public struct BoxConnection: Sendable {
  /// The ssh destination: `login@peer`, `peer` a NetBird name.
  public var destination: String

  public init(destination: String) {
    self.destination = destination
  }

  /// The configured box: `HARMONY_BOX` when set, else the one line
  /// `login@peer` in `~/.harmony/box`.
  public static func production(
    directories: HarmonyDirectories = .standard(),
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) throws -> BoxConnection {
    var text = environment["HARMONY_BOX"]
    if text == nil, FileManager.default.fileExists(atPath: directories.boxFile.path) {
      text = try String(contentsOf: directories.boxFile, encoding: .utf8)
    }
    guard let destination = text?.trimmingCharacters(in: .whitespacesAndNewlines),
          !destination.isEmpty, !destination.contains("\n")
    else { throw BoxError.notConfigured(directories.boxFile.path) }
    return BoxConnection(destination: destination)
  }

  /// Runs `script` on the box and returns its output.
  ///
  /// - Parameters:
  ///   - input: Bytes for the remote command's standard input (an upload, a
  ///     secret value); none by default.
  ///   - timeout: How long the whole call may take.
  /// - Throws: ``BoxError/timedOut`` past `timeout`, ``BoxError/failed`` on a
  ///   non-zero exit (with the output's end), or the error starting
  ///   `ssh`.
  @discardableResult
  public func run(_ script: BoxScript, input: Data? = nil, timeout: Duration) async throws -> BoxOutput {
    let process = Process()
    guard let ssh = ExecutableLocator.find("ssh") else { throw BoxError.sshNotFound }
    process.executableURL = ssh
    // BatchMode makes every prompt a failure instead of a wait; a new host
    // key is taken since the overlay is private; a stuck connect dies fast.
    // The scripts are privileged: `sudo -n` raises them for any login user
    // with passwordless sudo, which a root destination answers too.
    process.arguments = [
      "-o", "BatchMode=yes",
      "-o", "StrictHostKeyChecking=accept-new",
      "-o", "ConnectTimeout=15",
      destination, "sudo -n sh -c " + BoxScript.quoted(script.text),
    ]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    let inputPipe = Pipe()
    process.standardInput = inputPipe
    try process.run()
    try output.fileHandleForWriting.close()

    return try await withThrowingTaskGroup(of: BoxOutput?.self) { group in
      group.addTask {
        if let input { try inputPipe.fileHandleForWriting.write(contentsOf: input) }
        try inputPipe.fileHandleForWriting.close()
        var lines: [String] = []
        var tail = ""
        for await chunk in chunks(of: output.fileHandleForReading) {
          var parts = (tail + String(decoding: chunk, as: UTF8.self)).components(separatedBy: .newlines)
          tail = parts.removeLast()
          lines.append(contentsOf: parts)
        }
        if !tail.isEmpty { lines.append(tail) }
        while process.isRunning { try await Task.sleep(for: .milliseconds(25)) }
        return BoxOutput(status: process.terminationStatus, lines: lines)
      }
      group.addTask {
        try await Task.sleep(for: timeout)
        return nil
      }
      defer { group.cancelAll() }
      do {
        guard let first = try await group.next(), let result = first else {
          process.terminate()
          throw BoxError.timedOut(script.name, timeout)
        }
        guard result.status == 0 else {
          throw BoxError.failed(script.name, result.status, result.lines.suffix(40).joined(separator: "\n"))
        }
        return result
      } catch {
        if process.isRunning { process.terminate() }
        throw error
      }
    }
  }
}

/// The readable end of a pipe as data chunks, ending at EOF. Foundation's
/// `FileHandle` byte stream is unavailable on some platforms.
func chunks(of handle: FileHandle) -> AsyncStream<Data> {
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

/// What a remote command printed, and how it exited.
public struct BoxOutput: Sendable, Equatable {
  public var status: Int32
  public var lines: [String]

  public init(status: Int32, lines: [String]) {
    self.status = status
    self.lines = lines
  }

  public var text: String { lines.joined(separator: "\n") }
}

/// Why a box call failed.
public enum BoxError: Error, LocalizedError, Equatable {
  case notConfigured(String)
  case sshNotFound
  case timedOut(String, Duration)
  case failed(String, Int32, String)
  case unhealthy(String)

  public var errorDescription: String? {
    switch self {
    case .notConfigured(let path):
      "no box is set: put `login@peer` (a NetBird name) in \(path) or set HARMONY_BOX."
    case .sshNotFound: "ssh is not on PATH; the box is reached by ssh over NetBird."
    case .timedOut(let name, let timeout): "\(name) on the box did not finish within \(timeout)."
    case .failed(let name, let status, let tail): "\(name) on the box failed (status \(status)):\n\(tail)"
    case .unhealthy(let reason): "harmonyd is not healthy on the box: \(reason)"
    }
  }
}
