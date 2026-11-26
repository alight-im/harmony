import Foundation

/// The production box, reached only over NetBird (`netbird ssh`), never raw
/// ssh or Tailscale (docs/CLI.md, Server and box).
///
/// Every call has a timeout and its own standard input (empty unless given),
/// so a remote command can never wait on a terminal.
public struct BoxConnection: Sendable {
  /// The NetBird peer name.
  public var peer: String
  /// The login on the peer.
  public var login: String

  public init(peer: String, login: String) {
    self.peer = peer
    self.login = login
  }

  /// The AWS box Harmony runs on (docs/DATA.md, Running it on the box).
  public static let production = BoxConnection(peer: "server-main-priam-us-east-1.netbird.cloud", login: "root")

  /// Runs `script` on the box and returns its output.
  ///
  /// - Parameters:
  ///   - input: Bytes for the remote command's standard input (an upload, a
  ///     secret value); none by default.
  ///   - timeout: How long the whole call may take.
  /// - Throws: ``BoxError/timedOut`` past `timeout`, ``BoxError/failed`` on a
  ///   non-zero exit (with the output's end), or the error starting
  ///   `netbird`.
  @discardableResult
  public func run(_ script: BoxScript, input: Data? = nil, timeout: Duration) async throws -> BoxOutput {
    let process = Process()
    guard let netbird = ExecutableLocator.find("netbird") else { throw BoxError.noNetBird }
    process.executableURL = netbird
    process.arguments = ["ssh", "-login", login, peer, script.text]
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
        for try await line in output.fileHandleForReading.bytes.lines { lines.append(line) }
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
  case timedOut(String, Duration)
  case failed(String, Int32, String)
  case unhealthy(String)
  case noNetBird

  public var errorDescription: String? {
    switch self {
    case .noNetBird: "netbird is not on PATH; the box is reached only through NetBird."
    case .timedOut(let name, let timeout): "\(name) on the box did not finish within \(timeout)."
    case .failed(let name, let status, let tail): "\(name) on the box failed (status \(status)):\n\(tail)"
    case .unhealthy(let reason): "harmonyd is not healthy on the box: \(reason)"
    }
  }
}
