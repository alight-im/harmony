import ACSSDK
import AlightAccountSessions
import ArgumentParser
import Crypto
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyManagement
import HarmonyTunnelConfiguration

/// `harmony tunnel …`: this computer's tunnel (docs/apps CLI, Tunnel).
///
/// A standalone tunnel, which `install` sets up without the Mac app, runs as
/// a service of the platform's service manager (launchd, systemd, a Windows
/// scheduled task) and signs in with the computer's Alight Account in
/// `~/.alight`. Without one, `status` and `restart` act on the Mac app's own
/// tunnel agent.
struct TunnelCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "tunnel",
    abstract: "Install, start, stop and inspect this computer's tunnel.",
    subcommands: [Install.self, Uninstall.self, Start.self, Stop.self, Restart.self, Status.self]
  )

  struct Install: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "install",
      abstract: "Set this computer up as a standalone tunnel and start it.",
      discussion: """
        Signs in with this computer's Alight Account (run `harmony login` first), registers the \
        computer with the server, installs `harmony-tunnel` for this user and runs it as a service \
        that starts at sign-in. On a Mac it stands the Harmony app's own tunnel agent down, so this \
        is the Mac's only tunnel, and keeps the computer that agent registered. A Mac with that \
        agent's key and no Alight Account signed in keeps signing in with the key. Running it again \
        updates the program and keeps the computer.
        """
    )

    @OptionGroup var connection: AccountConnectionOptions

    @Option(help: "An already built harmony-tunnel to install; without one it is built from this checkout.", completion: .file())
    var program: String?

    @Option(help: "SwiftPM's --scratch-path for building harmony-tunnel; the tunnel package's .build without one.", completion: .directory)
    var scratchPath: String?

    @Option(help: "The computer's name as Harmony shows it; the host name without one.")
    var name: String?

    func run() async throws {
      let deployment = try connection.deployment
      guard let account = try HarmonyAlightAccount.select(connection.namedAlightAccount, deployment: deployment) else {
        guard let app = try TunnelCredentials.stored() else { throw TunnelAgentFailure.notSignedIn(deployment) }
        try await install(keeping: app)
        return
      }
      let environment = ProcessInfo.processInfo.environment
      let previous = try TunnelSettings.stored()
      let host = (connection.host ?? environment["HARMONY_HOST"]).flatMap { $0.isEmpty ? nil : $0 }
        ?? previous?.host ?? HarmonyServerAddress.syncHost(for: HarmonyServerAddress.standardHost)
      let port = connection.port ?? environment["HARMONY_SYNC_PORT"].flatMap { Int($0) }
        ?? previous?.port ?? HarmonyServerAddress.standardPort
      let roots = connection.trustRoots ?? environment["HARMONY_TLS_TRUST"] ?? previous?.trustRoots
      // The same computer keeps its device while it signs in as the same
      // account on the same server.
      let kept = previous.flatMap { $0.account == account.id && $0.host == host ? $0.device : nil }

      let built = try await builtProgram()
      let sessions = HarmonyAlightAccount.sessions()
      let id = account.id
      let server = AccountServer(
        host: host, port: port, signIn: { try await sessions.accessToken(account: id) }, trustRoots: roots)
      // Replacing the Mac app's agent keeps the computer it registered: its
      // model logins, conversations and folders name that device.
      let replaced: TunnelDevice?
      if kept == nil, let app = try TunnelCredentials.stored(), app.host == host {
        replaced = try await server.connect { try await $0.tunnelDevices().synced() }.first { $0.device == app.device }
      } else {
        replaced = nil
      }
      let device = kept ?? replaced?.device ?? UUID().uuidString.lowercased()
      let settings = TunnelSettings(device: device, account: account.id, host: host, port: port, trustRoots: roots)
      let computer = name ?? replaced?.name ?? ProcessInfo.processInfo.hostName
      // A standalone tunnel signs in with the Alight Account, never with a
      // device key: the device's key is random and kept nowhere.
      var generator = SystemRandomNumberGenerator()
      let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
      let save = TunnelDeviceSave(
        device: device, name: computer, platform: TunnelPlatform.current,
        keyHash: Data(SHA256.hash(data: key)).base64URLText, at: millisecondsNow())
      // Signing in and registering come first: when they fail, nothing on
      // this computer has changed.
      try await server.connect { try await $0.saveTunnelDevice(save) }
      let service = TunnelService()
      try Self.place(built, at: service.program)
      Console.standard("installed \(service.program.path(percentEncoded: false))")
      try settings.save()
      Console.standard("registered \(computer) (device \(device)) as Alight account \(account.id) on \(host)")

      try await Self.start(TunnelServiceControl())
    }

    /// Installs the program for a computer that only has the Mac app
    /// tunnel's key: the same device, already registered, with that key.
    private func install(keeping app: TunnelCredentials) async throws {
      let built = try await builtProgram()
      let service = TunnelService(signIn: .deviceKey)
      try Self.place(built, at: service.program)
      Console.standard("installed \(service.program.path(percentEncoded: false))")
      Console.standard("keeps device \(app.device) and its key on \(app.host)")
      try await Self.start(TunnelServiceControl(service: service))
    }

    /// The program to install: the one named, or one built from here.
    private func builtProgram() async throws -> URL {
      let built: URL
      if let program {
        built = URL(filePath: program)
      } else {
        built = try await TunnelBuild(scratchPath: scratchPath.map { URL(filePath: $0, directoryHint: .isDirectory) }).build()
      }
      guard FileManager.default.isExecutableFile(atPath: built.path(percentEncoded: false)) else {
        throw ValidationError("\(built.path(percentEncoded: false)) is not an executable")
      }
      return built
    }

    /// Makes the service this computer's only tunnel and starts it.
    private static func start(_ control: TunnelServiceControl) async throws {
      #if os(macOS)
        if try await control.standDownAppAgent() {
          Console.standard("stopped the Harmony app's tunnel agent; this standalone tunnel replaces it")
        }
      #endif
      try await control.install()
      let state = try await control.state()
      Console.standard(state.running ? "tunnel running (pid \(state.pid.map(String.init) ?? "?"))" : "tunnel \(state.detail)")
    }

    /// Copies `program` to `destination`, replacing an older one, executable,
    /// with the SwiftPM resource bundles beside it (`.bundle`, `.resources`),
    /// which the program finds next to itself. The folder holds only these.
    static func place(_ program: URL, at destination: URL) throws {
      guard FileManager.default.isExecutableFile(atPath: program.path(percentEncoded: false)) else {
        throw ValidationError("\(program.path(percentEncoded: false)) is not an executable")
      }
      let folder = destination.deletingLastPathComponent()
      if FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
        try FileManager.default.removeItem(at: folder)
      }
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.copyItem(at: program, to: destination)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path(percentEncoded: false))
      // SwiftPM's `release` and `debug` folders are links to the real one.
      let built = program.resolvingSymlinksInPath().deletingLastPathComponent()
      for item in try FileManager.default.contentsOfDirectory(at: built, includingPropertiesForKeys: nil)
      where ["bundle", "resources"].contains(item.pathExtension) {
        try FileManager.default.copyItem(at: item, to: folder.appending(path: item.lastPathComponent))
      }
    }
  }

  struct Uninstall: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "uninstall",
      abstract: "Stop the standalone tunnel, remove its service and program, and forget the computer on the server.",
      discussion: "On a Mac the Harmony app's own tunnel agent may start again, as the app set it up."
    )

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      let control = TunnelServiceControl()
      try await control.uninstall()
      if let settings = try TunnelSettings.stored() {
        let sessions = HarmonyAlightAccount.sessions()
        let account = settings.account
        let server = AccountServer(
          host: settings.host, port: settings.port, signIn: { try await sessions.accessToken(account: account) },
          trustRoots: settings.trustRoots)
        try await server.connect { try await $0.deleteTunnelDevice(TunnelDeviceTarget(device: settings.device)) }
        Console.standard("removed device \(settings.device) from \(settings.host)")
        let replica = HarmonySupport.harmony.appending(path: "tunnel", directoryHint: .isDirectory)
          .appending(path: settings.device, directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: replica.path(percentEncoded: false)) {
          try FileManager.default.removeItem(at: replica)
        }
        try TunnelSettings.remove()
      }
      // The program's folder holds only it and its resource bundles.
      let folder = TunnelService.installedProgram.deletingLastPathComponent()
      if FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
        try FileManager.default.removeItem(at: folder)
      }
      #if os(macOS)
        try await control.restoreAppAgent()
      #endif
      Console.standard("standalone tunnel removed")
    }
  }

  struct Start: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "start", abstract: "Start the standalone tunnel.")

    func run() async throws {
      let control = TunnelServiceControl()
      try await control.start()
      Console.standard("tunnel \(try await control.state().detail)")
    }
  }

  struct Stop: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "stop",
      abstract: "Stop the standalone tunnel until it is started again or the person signs in again.",
      discussion: "Calls it was running are answered as interrupted when it starts again."
    )

    func run() async throws {
      let control = TunnelServiceControl()
      try await control.stop()
      Console.standard("tunnel \(try await control.state().detail)")
    }
  }

  struct Status: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "status",
      abstract: "Running, version, last heartbeat, calls in flight and compiler cache state."
    )

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let cache = try HSRCache.current()
      let report: TunnelStatus
      let settings = try TunnelSettings.stored()
      let state = try await TunnelServiceControl().state()
      if settings != nil || state.installed {
        report = TunnelStatus(
          kind: "standalone", running: state.running, pid: state.pid,
          program: TunnelService.installedProgram.path(percentEncoded: false), version: state.detail,
          device: try settings?.device ?? TunnelCredentials.stored()?.device, account: settings?.account, cache: cache)
      } else {
        let local = try await TunnelAgentProcess.current()
        report = TunnelStatus(
          kind: "app", running: local.pid != nil, pid: local.pid, program: local.program, version: local.version,
          device: try TunnelCredentials.stored()?.device, account: nil, cache: cache)
      }
      var shown = report
      if let device = report.device {
        let (seen, calls) = try await connection.resolve().connect { connection in
          async let devices = connection.tunnelDevices().synced()
          async let calls = connection.tunnelCalls(device).synced()
          return try await (devices.first { $0.device == device }?.seen, calls)
        }
        shown.lastHeartbeat = seen
        shown.callsInFlight = calls.map { "\($0.call) \($0.input.tool) \($0.state.rawValue) \($0.folder)" }
      }
      try output.print(shown) { shown.text }
    }
  }

  struct Restart: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "restart",
      abstract: "Restart this computer's tunnel: the standalone one, else the Mac app's agent.",
      discussion: "Calls it was running are answered as interrupted when it starts again."
    )

    func run() async throws {
      if try await TunnelServiceControl().state().installed {
        try await TunnelServiceControl().restart()
        Console.standard("restarted the standalone tunnel")
        return
      }
      #if os(macOS)
        let target = "gui/\(getuid())/\(TunnelService.appLaunchdLabel)"
        let status = try await ProcessRunner.run(Command(executable: "launchctl", arguments: ["kickstart", "-k", target]))
        guard status == 0 else { throw TunnelAgentFailure.restartFailed(status) }
        Console.standard("restarted \(TunnelService.appLaunchdLabel)")
      #else
        throw TunnelServiceFailure.notInstalled
      #endif
    }
  }
}

/// What `harmony tunnel status` reports.
struct TunnelStatus: Encodable, Sendable {
  /// `standalone` (installed with `harmony tunnel install`) or `app` (the
  /// Mac app's agent).
  var kind: String
  var running: Bool
  var pid: Int?
  var program: String?
  var version: String?
  var device: String?
  /// The Alight account a standalone tunnel signs in as.
  var account: String?
  var cache: HSRCache
  var lastHeartbeat: Int64?
  var callsInFlight: [String] = []

  var text: String {
    var lines = ["\(kind) tunnel: " + (running ? "running (pid \(pid.map(String.init) ?? "?"))" : "not running")]
    if let program { lines.append("program: \(program)") }
    if let version { lines.append((kind == "standalone" ? "service: " : "version: ") + version) }
    lines.append("device: \(device ?? "(tunnel not turned on)")")
    if let account { lines.append("signs in as Alight account \(account)") }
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

extension TunnelPlatform {
  /// The platform this computer runs.
  static var current: TunnelPlatform {
    #if os(macOS)
      .macOS
    #elseif os(Windows)
      .windows
    #else
      .linux
    #endif
  }
}

extension Data {
  /// The data as unpadded base64url text.
  var base64URLText: String {
    base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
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
          executable: "launchctl", arguments: ["print", "gui/\(getuid())/\(TunnelService.appLaunchdLabel)"]))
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
  case unreadableCache(String)
  /// No Alight account of the environment is signed in on this computer.
  case notSignedIn(AlightDeployment)

  var description: String {
    switch self {
    case .restartFailed(let status): "launchctl kickstart of \(TunnelService.appLaunchdLabel) exited with \(status)"
    case .unreadableCache(let path): "could not list \(path)"
    case .notSignedIn(let deployment):
      "no \(deployment.rawValue) Alight account is signed in on this computer; run `harmony login`"
        + (deployment == .production ? "" : " --alight-environment \(deployment.rawValue)") + " first"
    }
  }
}
