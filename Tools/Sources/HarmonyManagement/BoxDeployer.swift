import Foundation

/// Deploys harmonyd to the box: builds it for Linux, installs it keeping the
/// running one for rollback, waits until it is healthy, and rolls back when
/// it is not (Harmony CLI spec, Server).
///
/// It was written for the Lightsail box harmonyd used to run on, which no
/// longer exists: production harmonyd runs on ACS as `harmony-eu`, so this
/// has nothing to deploy to.
public struct BoxDeployer: Sendable {
  public let box: BoxConnection
  public let workspace: HarmonyWorkspace
  public let console: Console
  /// How long a new harmonyd has to start listening.
  /// How long harmonyd has to come up: it runs pending database migrations
  /// before it listens (Harmony data, Database migrations), and on a large
  /// store reading every block first alone takes a minute.
  public var healthWindow = Duration.seconds(600)

  public init(box: BoxConnection? = nil, workspace: HarmonyWorkspace, console: Console) throws {
    self.box = try box ?? .production()
    self.workspace = workspace
    self.console = console
  }

  /// The Swift SDK harmonyd is built with for the box (x86_64: the box it
  /// was written for was x86-64).
  static let linuxSDK = "x86_64-swift-linux-musl"
  static let scratch = ".build-linux-x86_64"

  /// Builds, installs, waits for health, rolls back on failure.
  ///
  /// - Throws: The build's failure; the install's; ``BoxError/unhealthy``
  ///   after a rollback when the new harmonyd did not come up.
  public func deploy() async throws {
    let server = workspace.root.appending(path: "Server", directoryHint: .isDirectory)
    console("building harmonyd for Linux (release)")
    try await build(in: server)
    let release = server.appending(path: "\(Self.scratch)/release", directoryHint: .isDirectory)
    let archive = try await self.archive(release)
    console("installing on the box (\(archive.count / 1_000_000) MB)")
    let started = Self.journalTime(Date())
    try await box.run(.install, input: archive, timeout: .seconds(600))
    do {
      try await waitHealthy(since: started)
      console("harmonyd is healthy")
    } catch {
      console("harmonyd did not come up: \(error); rolling back")
      try await box.run(.rollback, timeout: .seconds(120))
      throw BoxError.unhealthy("\(error); the previous binary is back")
    }
  }

  /// Polls until harmonyd is active and has said it listens since `since`.
  public func waitHealthy(since: String) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + healthWindow
    var last = "no answer"
    while clock.now < deadline {
      let output = try await box.run(.health(since: since), timeout: .seconds(30))
      let values = Dictionary(
        output.lines.compactMap { line -> (String, String)? in
          let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
          return parts.count == 2 ? (parts[0], parts[1]) : nil
        }, uniquingKeysWith: { _, new in new })
      last = "state \(values["active"] ?? "?"), listening \(values["listening"] ?? "?")"
      if values["active"] == "failed" { throw BoxError.unhealthy("systemd reports it failed") }
      if values["active"] == "active", let listening = values["listening"].flatMap(Int.init), listening > 0 {
        return
      }
      try await Task.sleep(for: .seconds(3))
    }
    throw BoxError.unhealthy("not listening within \(healthWindow) (\(last))")
  }

  private func build(in server: URL) async throws {
    let toolchain = try await toolchainIdentifier()
    let command = Command(
      executable: "swift",
      arguments: [
        "build", "-c", "release", "--swift-sdk", Self.linuxSDK, "--product", "harmonyd",
        "--scratch-path", Self.scratch,
      ],
      directory: server, environment: ["TOOLCHAINS": toolchain])
    try await ProcessRunner.stream(command, to: console)
  }

  /// The installed Swift 6.4.2 toolchain's bundle identifier, which
  /// `TOOLCHAINS` selects.
  private func toolchainIdentifier() async throws -> String {
    let plist = FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Library/Developer/Toolchains/swift-6.4.2-RELEASE.xctoolchain/Info.plist")
    let lines = try await ProcessRunner.output(of: Command(
      executable: "plutil", arguments: ["-extract", "CFBundleIdentifier", "raw", plist.path]))
    guard let identifier = lines.first, !identifier.isEmpty else {
      throw ToolError.commandFailed(command: "plutil CFBundleIdentifier", status: 1)
    }
    return identifier
  }

  /// harmonyd and its resource bundles as a gzipped tar.
  private func archive(_ release: URL) async throws -> Data {
    let bundles = try FileManager.default.contentsOfDirectory(atPath: release.path).filter { $0.hasSuffix(".bundle") }
    let process = Process()
    guard let tar = ExecutableLocator.find("tar") else { throw ToolError.commandFailed(command: "tar", status: 127) }
    process.executableURL = tar
    process.currentDirectoryURL = release
    process.arguments = ["-czf", "-", "harmonyd"] + bundles.sorted()
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    let data = try output.fileHandleForReading.readToEnd() ?? Data()
    while process.isRunning { try await Task.sleep(for: .milliseconds(25)) }
    guard process.terminationStatus == 0 else {
      throw ToolError.commandFailed(command: "tar harmonyd", status: process.terminationStatus)
    }
    return data
  }

  /// `date` as journalctl reads it, in UTC.
  public static func journalTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss 'UTC'"
    return formatter.string(from: date)
  }
}
