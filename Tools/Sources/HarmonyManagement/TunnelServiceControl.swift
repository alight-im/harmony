import Foundation
import HarmonyTunnelConfiguration

/// Installs, starts, stops and reads a standalone tunnel's service through
/// the platform's service manager (docs/apps CLI, Tunnel): `launchctl` in
/// the person's GUI domain on macOS, `systemctl --user` on Linux, `schtasks`
/// on Windows. Programs are found on `PATH`.
public struct TunnelServiceControl: Sendable {
  public let service: TunnelService
  let console: Console

  public init(service: TunnelService = TunnelService(), console: Console = .standard) {
    self.service = service
    self.console = console
  }

  /// Writes the service's definition and starts it, replacing one installed
  /// before.
  public func install() async throws {
    #if os(macOS)
      let file = TunnelService.launchAgentFile
      if try await loaded() { try await launchctl(["bootout", target]) }
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try service.launchAgent().write(to: file, options: [.atomic])
      try await launchctl(["enable", target])
      try await launchctl(["bootstrap", domain, file.path(percentEncoded: false)])
    #elseif os(Linux)
      let file = TunnelService.systemdUnitFile
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(service.systemdUnitText.utf8).write(to: file, options: [.atomic])
      try await systemctl(["daemon-reload"])
      try await systemctl(["enable", TunnelService.systemdUnit])
      try await systemctl(["restart", TunnelService.systemdUnit])
    #elseif os(Windows)
      try await schtasks([
        "/Create", "/TN", TunnelService.windowsTask, "/TR", service.windowsTaskCommand, "/SC", "ONLOGON", "/F",
      ])
      try await schtasks(["/Run", "/TN", TunnelService.windowsTask])
    #else
      throw ToolError.unsupportedPlatform("installing the tunnel's service")
    #endif
  }

  /// Stops the service and removes its definition. Nothing to remove is not
  /// a failure.
  public func uninstall() async throws {
    #if os(macOS)
      if try await loaded() { try await launchctl(["bootout", target]) }
      try FileManager.default.removeItemIfPresent(at: TunnelService.launchAgentFile)
    #elseif os(Linux)
      let file = TunnelService.systemdUnitFile
      if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
        try await systemctl(["disable", "--now", TunnelService.systemdUnit])
        try FileManager.default.removeItem(at: file)
        try await systemctl(["daemon-reload"])
      }
    #elseif os(Windows)
      if try await state().installed {
        try await schtasks(["/End", "/TN", TunnelService.windowsTask])
        try await schtasks(["/Delete", "/TN", TunnelService.windowsTask, "/F"])
      }
    #else
      throw ToolError.unsupportedPlatform("removing the tunnel's service")
    #endif
  }

  /// Starts the installed service; it then also starts at every sign-in.
  public func start() async throws {
    try await requireInstalled()
    #if os(macOS)
      if try await !loaded() {
        try await launchctl(["bootstrap", domain, TunnelService.launchAgentFile.path(percentEncoded: false)])
      } else {
        try await launchctl(["kickstart", target])
      }
    #elseif os(Linux)
      try await systemctl(["start", TunnelService.systemdUnit])
    #elseif os(Windows)
      try await schtasks(["/Run", "/TN", TunnelService.windowsTask])
    #endif
  }

  /// Stops the service until the next ``start()``, ``restart()`` or
  /// sign-in. Calls it was running are answered as interrupted when it
  /// starts again.
  public func stop() async throws {
    try await requireInstalled()
    #if os(macOS)
      // KeepAlive would start a killed agent again: unloading stops it.
      if try await loaded() { try await launchctl(["bootout", target]) }
    #elseif os(Linux)
      try await systemctl(["stop", TunnelService.systemdUnit])
    #elseif os(Windows)
      try await schtasks(["/End", "/TN", TunnelService.windowsTask])
    #endif
  }

  /// Stops the service and starts it again.
  public func restart() async throws {
    try await requireInstalled()
    #if os(macOS)
      if try await loaded() {
        try await launchctl(["kickstart", "-k", target])
      } else {
        try await start()
      }
    #elseif os(Linux)
      try await systemctl(["restart", TunnelService.systemdUnit])
    #elseif os(Windows)
      try await stop()
      try await start()
    #endif
  }

  /// The service as the service manager reports it.
  public func state() async throws -> TunnelServiceState {
    #if os(macOS)
      let installed = FileManager.default.fileExists(atPath: TunnelService.launchAgentFile.path(percentEncoded: false))
      var lines: [String] = []
      let status = try await ProcessRunner.run(Command(executable: "launchctl", arguments: ["print", target])) {
        lines.append($0)
      }
      // `launchctl print` fails for a label that is not loaded.
      guard status == 0 else {
        return TunnelServiceState(installed: installed, running: false, pid: nil, detail: installed ? "stopped" : "not installed")
      }
      let pid = Self.value("pid", in: lines).flatMap { Int($0) }
      return TunnelServiceState(
        installed: installed, running: pid != nil, pid: pid, detail: Self.value("state", in: lines) ?? "loaded")
    #elseif os(Linux)
      let lines = try await ProcessRunner.output(of: Command(
        executable: "systemctl",
        arguments: ["--user", "show", TunnelService.systemdUnit, "--property=LoadState,ActiveState,MainPID"]))
      let fields = Dictionary(
        lines.compactMap { line -> (String, String)? in
          guard let equals = line.firstIndex(of: "=") else { return nil }
          return (String(line[..<equals]), String(line[line.index(after: equals)...]))
        }, uniquingKeysWith: { $1 })
      let pid = fields["MainPID"].flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
      let active = fields["ActiveState"] ?? "unknown"
      return TunnelServiceState(
        installed: fields["LoadState"] == "loaded", running: active == "active", pid: pid, detail: active)
    #elseif os(Windows)
      var lines: [String] = []
      let status = try await ProcessRunner.run(Command(
        executable: "schtasks", arguments: ["/Query", "/TN", TunnelService.windowsTask, "/FO", "LIST"])) {
        lines.append($0)
      }
      guard status == 0 else { return TunnelServiceState(installed: false, running: false, pid: nil, detail: "not installed") }
      let detail = lines.lazy.map { $0.trimmingCharacters(in: .whitespaces) }
        .first { $0.hasPrefix("Status:") }
        .map { $0.dropFirst("Status:".count).trimmingCharacters(in: .whitespaces) } ?? "unknown"
      return TunnelServiceState(installed: true, running: detail == "Running", pid: nil, detail: detail)
    #else
      throw ToolError.unsupportedPlatform("reading the tunnel's service")
    #endif
  }

  private func requireInstalled() async throws {
    guard try await state().installed else { throw TunnelServiceFailure.notInstalled }
  }

  /// The value of `key = value` in `launchctl print`'s output.
  static func value(_ key: String, in lines: [String]) -> String? {
    lines.lazy.map { $0.trimmingCharacters(in: .whitespaces) }
      .first { $0.hasPrefix("\(key) = ") }
      .map { String($0.dropFirst(key.count + 3)) }
  }

  #if os(macOS)
    /// The person's GUI domain, `gui/<uid>`.
    var domain: String { "gui/\(getuid())" }
    /// The standalone agent's service target.
    var target: String { "\(domain)/\(TunnelService.launchdLabel)" }
    /// The Mac app's agent's service target.
    var appTarget: String { "\(domain)/\(TunnelService.appLaunchdLabel)" }

    /// Whether launchd has the standalone agent loaded now.
    func loaded() async throws -> Bool {
      // `launchctl print` fails for a label that is not loaded.
      try await ProcessRunner.run(Command(executable: "launchctl", arguments: ["print", target])) == 0
    }

    /// Stops the Mac app's own tunnel agent and keeps it from starting again
    /// at sign-in, so the standalone tunnel is this Mac's only one. Answers
    /// whether it was loaded.
    public func standDownAppAgent() async throws -> Bool {
      let loaded = try await ProcessRunner.run(Command(executable: "launchctl", arguments: ["print", appTarget])) == 0
      if loaded { try await launchctl(["bootout", appTarget]) }
      try await launchctl(["disable", appTarget])
      return loaded
    }

    /// Lets the Mac app's agent start again at sign-in, as the app registered
    /// it, once no standalone tunnel replaces it.
    public func restoreAppAgent() async throws {
      try await launchctl(["enable", appTarget])
    }

    private func launchctl(_ arguments: [String]) async throws {
      console("launchctl \(arguments.joined(separator: " "))")
      _ = try await ProcessRunner.output(of: Command(executable: "launchctl", arguments: arguments))
    }
  #elseif os(Linux)
    private func systemctl(_ arguments: [String]) async throws {
      console("systemctl --user \(arguments.joined(separator: " "))")
      _ = try await ProcessRunner.output(of: Command(executable: "systemctl", arguments: ["--user"] + arguments))
    }
  #elseif os(Windows)
    private func schtasks(_ arguments: [String]) async throws {
      console("schtasks \(arguments.joined(separator: " "))")
      _ = try await ProcessRunner.output(of: Command(executable: "schtasks", arguments: arguments))
    }
  #endif
}

/// A failure acting on a standalone tunnel's service.
public enum TunnelServiceFailure: Error, CustomStringConvertible {
  case notInstalled

  public var description: String {
    switch self {
    case .notInstalled: "no standalone tunnel is installed on this computer; run `harmony tunnel install`"
    }
  }
}
