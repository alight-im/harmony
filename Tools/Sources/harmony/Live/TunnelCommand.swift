import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyManagement

/// `harmony tunnel status|restart`: this computer's tunnel agent
/// (docs/CLI.md, Live debugging).
struct TunnelCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "tunnel",
    abstract: "Inspect and restart this computer's tunnel agent.",
    subcommands: [Status.self, Restart.self]
  )

  /// The launch agent the Mac app registers (docs/DATA.md, Tunnel).
  static let label = "ai.sunday.harmony.tunnel"

  struct Status: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "status",
      abstract: "Running, version, last heartbeat, calls in flight and compiler cache state."
    )

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let local = try await TunnelAgentProcess.current()
      let cache = try HSRCache.current()
      let signIn = try TunnelSignIn.stored()
      var report = TunnelStatus(
        running: local.pid != nil, pid: local.pid, program: local.program, version: local.version,
        device: signIn?.device, cache: cache)
      if let signIn {
        let device = signIn.device
        let (seen, calls) = try await connection.resolve().connect { connection in
          async let devices = connection.tunnelDevices().synced()
          async let calls = connection.tunnelCalls(device).synced()
          return try await (devices.first { $0.device == device }?.seen, calls)
        }
        report.lastHeartbeat = seen
        report.callsInFlight = calls.map { "\($0.call) \($0.input.tool) \($0.state.rawValue) \($0.folder)" }
      }
      try output.print(report) { report.text }
    }
  }

  struct Restart: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "restart",
      abstract: "Restart this computer's tunnel agent.",
      discussion: "Calls it was running are answered as interrupted when it starts again."
    )

    func run() async throws {
      #if os(macOS)
        let status = try await ProcessRunner.run(Command(
          executable: "/bin/launchctl", arguments: ["kickstart", "-k", "gui/\(getuid())/\(TunnelCommand.label)"]))
        guard status == 0 else { throw TunnelAgentFailure.restartFailed(status) }
        Console.standard("restarted \(TunnelCommand.label)")
      #else
        throw TunnelAgentFailure.unsupportedPlatform
      #endif
    }
  }
}

/// What `harmony tunnel status` reports.
struct TunnelStatus: Encodable, Sendable {
  var running: Bool
  var pid: Int?
  var program: String?
  var version: String?
  var device: String?
  var cache: HSRCache
  var lastHeartbeat: Int64?
  var callsInFlight: [String] = []

  var text: String {
    var lines = [running ? "running (pid \(pid.map(String.init) ?? "?"))" : "not running"]
    if let program { lines.append("program: \(program)") }
    if let version { lines.append("version: \(version)") }
    lines.append("device: \(device ?? "(tunnel not turned on)")")
    if let lastHeartbeat {
      let age = (millisecondsNow() - lastHeartbeat) / 1000
      lines.append("last heartbeat: \(lastHeartbeat.timestampText) (\(age) s ago)")
    } else if device != nil {
      lines.append("last heartbeat: never")
    }
    lines.append("calls in flight: \(callsInFlight.count)")
    lines += callsInFlight.map { "  \($0)" }
    lines.append("compiler cache: \(cache.text)")
    return lines.joined(separator: "\n")
  }
}

/// The tunnel agent process on this computer, as launchd knows it.
struct TunnelAgentProcess: Sendable {
  var pid: Int?
  var program: String?
  var version: String?

  static func current() async throws -> TunnelAgentProcess {
    #if os(macOS)
      let lines: [String]
      do {
        lines = try await ProcessRunner.output(of: Command(
          executable: "/bin/launchctl", arguments: ["print", "gui/\(getuid())/\(TunnelCommand.label)"]))
      } catch {
        // launchctl fails when the agent is not registered: the tunnel is off.
        return TunnelAgentProcess(pid: nil, program: nil, version: "not registered: \(error)")
      }
      func value(_ key: String) -> String? {
        lines.lazy.map { $0.trimmingCharacters(in: .whitespaces) }
          .first { $0.hasPrefix("\(key) = ") }
          .map { String($0.dropFirst(key.count + 3)) }
      }
      let program = value("program")
      return TunnelAgentProcess(pid: value("pid").flatMap { Int($0) }, program: program, version: try program.flatMap(Self.version))
    #else
      return TunnelAgentProcess(pid: nil, program: nil, version: nil)
    #endif
  }

  /// The version of the app bundle `program` is in: `CFBundleShortVersionString (CFBundleVersion)`.
  private static func version(of program: String) throws -> String? {
    var url = URL(filePath: program)
    while url.pathComponents.count > 1, url.pathExtension != "app" { url.deleteLastPathComponent() }
    let info = url.appending(path: "Contents/Info.plist")
    guard url.pathExtension == "app", FileManager.default.fileExists(atPath: info.path(percentEncoded: false)) else { return nil }
    let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil) as? [String: Any]
    let short = plist?["CFBundleShortVersionString"] as? String ?? "?"
    let build = plist?["CFBundleVersion"] as? String ?? "?"
    return "\(short) (\(build))"
  }
}

/// The state of HSR's compiler cache on this computer: the script package,
/// its modules and Wasmtime's builds (PLUGIN_ARCHITECTURE.md, Engine).
struct HSRCache: Encodable, Sendable {
  var path: String
  var exists: Bool
  var bytes: Int64
  var files: Int
  var newest: Int64?

  var text: String {
    guard exists else { return "\(path) (empty: the next script builds it)" }
    let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    return "\(path), \(size) in \(files) files" + (newest.map { ", last written \($0.timestampText)" } ?? "")
  }

  static func current() throws -> HSRCache {
    #if os(Linux)
      let base = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"].map { URL(filePath: $0) }
        ?? URL.homeDirectory.appending(path: ".cache")
    #else
      let base = URL.cachesDirectory
    #endif
    let directory = base.appending(path: "Harmony/HSR", directoryHint: .isDirectory)
    let path = directory.path(percentEncoded: false)
    guard FileManager.default.fileExists(atPath: path) else {
      return HSRCache(path: path, exists: false, bytes: 0, files: 0, newest: nil)
    }
    let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
    guard let walk = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys) else {
      throw TunnelAgentFailure.unreadableCache(path)
    }
    var bytes: Int64 = 0
    var files = 0
    var newest: Date?
    for case let file as URL in walk {
      let values = try file.resourceValues(forKeys: Set(keys))
      guard values.isRegularFile == true else { continue }
      files += 1
      bytes += Int64(values.fileSize ?? 0)
      if let modified = values.contentModificationDate, modified > newest ?? .distantPast { newest = modified }
    }
    return HSRCache(
      path: path, exists: true, bytes: bytes, files: files,
      newest: newest.map { Int64($0.timeIntervalSince1970 * 1000) })
  }
}

/// A failure acting on the local tunnel agent.
enum TunnelAgentFailure: Error, CustomStringConvertible {
  case restartFailed(Int32)
  case unsupportedPlatform
  case unreadableCache(String)

  var description: String {
    switch self {
    case .restartFailed(let status): "launchctl kickstart of \(TunnelCommand.label) exited with \(status)"
    case .unsupportedPlatform: "restarting the tunnel agent is built for macOS only so far"
    case .unreadableCache(let path): "could not list \(path)"
    }
  }
}
