#if os(macOS) || os(Linux)
import Foundation

/// The person's login environment: what their login shells set up (`PATH`
/// with swiftly, Homebrew, `~/.local/bin`, their tools), which every process
/// the tunnel starts runs with, bash-mode commands and Apps' host tools
/// alike.
///
/// The tunnel is a launch agent (a systemd user service on Linux), whose own
/// environment is the system's bare minimum (`PATH=/usr/bin:/bin:/usr/sbin:/sbin`
/// on macOS): with it, `swift` was Xcode's instead of the person's toolchain
/// and their installed tools (`meshscale`, `kcode`, `harmony`) were not found,
/// so Harmony and their terminal disagreed about what a command means.
public enum HSRLoginEnvironment {
  /// The login environment, read once per tunnel run; the tunnel's own
  /// environment, with why, when the login shell could not be read.
  public static let current: Result<[String: String], HSRLoginEnvironmentError> = read()

  /// The login environment, or the tunnel's own when it could not be read.
  public static var values: [String: String] {
    switch current {
    case .success(let environment): environment
    case .failure: ProcessInfo.processInfo.environment
    }
  }

  /// The folders of the login `PATH`, in order.
  public static var path: [String] {
    (values["PATH"] ?? "").split(separator: ":").map(String.init)
  }

  /// The login environments of the person's shell (`$SHELL`) and of zsh and
  /// bash, whichever are installed: the first that reads is the base, and
  /// `PATH` joins every one's folders in order, without repeats, then the
  /// agent's own. A tool added to `PATH` in `.zshrc` or in `.bashrc` is found
  /// either way.
  static func read() -> Result<[String: String], HSRLoginEnvironmentError> {
    let own = ProcessInfo.processInfo.environment
    let agentPath = (own["PATH"] ?? "").split(separator: ":").map(String.init)
    var shells: [String] = []
    if let shell = own["SHELL"], !shell.isEmpty { shells.append(shell) }
    for name in ["zsh", "bash"] {
      // The agent's own PATH holds the system's shells.
      if let found = agentPath.map({ URL(filePath: $0).appending(path: name).path(percentEncoded: false) })
        .first(where: FileManager.default.isExecutableFile(atPath:)),
        !shells.contains(where: { URL(filePath: $0).resolvingSymlinksInPath() == URL(filePath: found).resolvingSymlinksInPath() })
      {
        shells.append(found)
      }
    }
    guard !shells.isEmpty else { return .failure(.noShell) }
    var base: [String: String]?
    var path: [String] = []
    var firstError: HSRLoginEnvironmentError?
    for shell in shells {
      switch read(shell: shell) {
      case .success(let environment):
        if base == nil { base = environment }
        for folder in (environment["PATH"] ?? "").split(separator: ":").map(String.init) where !path.contains(folder) {
          path.append(folder)
        }
      case .failure(let error):
        if firstError == nil { firstError = error }
      }
    }
    guard var environment = base else { return .failure(firstError ?? .noShell) }
    for folder in agentPath where !path.contains(folder) { path.append(folder) }
    environment["PATH"] = path.joined(separator: ":")
    return .success(environment)
  }

  /// The environment `shell` ends with, read as a login, interactive shell
  /// so both its profile and its rc file count.
  static func read(shell: String) -> Result<[String: String], HSRLoginEnvironmentError> {
    let marker = "__HARMONY_LOGIN_ENVIRONMENT__"
    let process = Process()
    process.executableURL = URL(filePath: shell)
    process.arguments = ["-l", "-i", "-c", "printf '\(marker)'; env -0"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    do {
      try process.run()
    } catch {
      return .failure(.couldNotStart(shell, "\(error)"))
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { return .failure(.failed(shell, process.terminationStatus)) }
    // Anything the shell's startup files print comes before the marker.
    guard let text = String(data: data, encoding: .utf8), let start = text.range(of: marker) else {
      return .failure(.unreadable(shell))
    }
    var environment: [String: String] = [:]
    for entry in text[start.upperBound...].split(separator: "\0") {
      guard let equals = entry.firstIndex(of: "=") else { continue }
      environment[String(entry[..<equals])] = String(entry[entry.index(after: equals)...])
    }
    guard environment["PATH"] != nil else { return .failure(.unreadable(shell)) }
    return .success(environment)
  }
}

/// Why the person's login environment could not be read; the tunnel then
/// runs processes with its own, and logs this.
public enum HSRLoginEnvironmentError: Error, Sendable, Equatable, CustomStringConvertible {
  case noShell
  case couldNotStart(String, String)
  case failed(String, Int32)
  case unreadable(String)

  public var description: String {
    switch self {
    case .noShell: "SHELL is not set, so the login environment is unknown"
    case .couldNotStart(let shell, let error): "could not start the login shell \(shell): \(error)"
    case .failed(let shell, let status): "the login shell \(shell) exited with \(status) while reading its environment"
    case .unreadable(let shell): "the login shell \(shell) printed no environment Harmony could read"
    }
  }
}
#endif
