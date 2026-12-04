import AlightAccountSessions
import ArgumentParser
import Crypto
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyManagement
import HarmonyTunnelConfiguration

extension CloudCommand {
  /// `harmony cloud serve`: what the `harmony-cloud` template's sandbox runs
  /// (docs/apps CLI, Cloud; Infrastructure: Sandbox, First customer: Harmony
  /// Cloud). It signs the sandbox in with its delegated identity, registers
  /// it as the account's Cloud, makes Cloud's Work folders, keeps the Swift
  /// toolchain Harmony pins, then runs the standalone tunnel in the
  /// foreground for as long as the sandbox runs.
  struct Serve: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "serve",
      abstract: "Run this sandbox as your Cloud computer (the harmony-cloud template's entry point).",
      shouldDisplay: false
    )

    @OptionGroup var connection: AccountConnectionOptions

    @Option(help: "The harmony-tunnel to run (or HARMONY_TUNNEL_PROGRAM); the installed one, else harmony-tunnel on PATH, without one.")
    var program: String?

    @Option(help: "The Swift toolchain swiftly keeps (or HARMONY_SWIFT_TOOLCHAIN); none without one.")
    var toolchain: String?

    func run() async throws {
      let environment = ProcessInfo.processInfo.environment
      let sessions = HarmonyAlightAccount.sessions()
      if let account = try await SandboxIdentityAdoption.adopt(
        from: environment, into: AlightSandboxIdentityStore(sessions: sessions))
      {
        Console.standard("signed in as Alight account \(account) with the sandbox's identity")
      }
      let deployment = try connection.deployment
      guard let account = try HarmonyAlightAccount.select(connection.namedAlightAccount, deployment: deployment) else {
        throw TunnelAgentFailure.notSignedIn(deployment)
      }
      let previous = try TunnelSettings.stored()
      let host = (connection.host ?? environment["HARMONY_HOST"]).flatMap { $0.isEmpty ? nil : $0 }
        ?? previous?.host ?? HarmonyServerAddress.syncHost(for: HarmonyServerAddress.standardHost)
      let port = connection.port ?? environment["HARMONY_SYNC_PORT"].flatMap { Int($0) }
        ?? previous?.port ?? HarmonyServerAddress.standardPort
      let roots = connection.trustRoots ?? environment["HARMONY_TLS_TRUST"] ?? previous?.trustRoots
      // The sandbox keeps its device across restarts: its settings live in
      // the persistent home.
      let device = previous.flatMap { $0.account == account.id && $0.host == host ? $0.device : nil }
        ?? UUID().uuidString.lowercased()
      let id = account.id
      let server = AccountServer(
        host: host, port: port, signIn: { try await sessions.accessToken(account: id) }, trustRoots: roots)
      var generator = SystemRandomNumberGenerator()
      let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
      let save = TunnelDeviceSave(
        device: device, name: "Cloud", platform: TunnelPlatform.current,
        keyHash: Data(SHA256.hash(data: key)).base64URLText, at: millisecondsNow(), cloud: true)
      let folders = try await server.connect { connection in
        try await connection.saveTunnelDevice(save)
        return try await connection.workFolders().synced().filter { $0.device == nil }.map(\.path)
      }
      try TunnelSettings(device: device, account: account.id, host: host, port: port, trustRoots: roots).save()
      Console.standard("registered this sandbox as Cloud (device \(device)) on \(host)")
      for folder in folders {
        try FileManager.default.createDirectory(at: URL(filePath: folder, directoryHint: .isDirectory), withIntermediateDirectories: true)
      }
      if let version = (toolchain ?? environment["HARMONY_SWIFT_TOOLCHAIN"]).flatMap({ $0.isEmpty ? nil : $0 }) {
        // Installing a version swiftly already has only makes it the one in use.
        let status = try await Self.run("swiftly", ["install", "--use", "--assume-yes", version])
        guard status == 0 else { throw CloudServeFailure.toolchain(version, status) }
      }
      let tunnel = program ?? environment["HARMONY_TUNNEL_PROGRAM"].flatMap { $0.isEmpty ? nil : $0 }
        ?? (FileManager.default.isExecutableFile(atPath: TunnelService.installedProgram.path(percentEncoded: false))
          ? TunnelService.installedProgram.path(percentEncoded: false) : "harmony-tunnel")
      let status = try await Self.run(tunnel, [TunnelService.standaloneFlag])
      throw ExitCode(status)
    }

    /// Runs `executable` (a path, or a name looked up on PATH) with this
    /// process's output and answers its exit status.
    static func run(_ executable: String, _ arguments: [String]) async throws -> Int32 {
      let process = Process()
      if executable.contains("/") {
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
      } else {
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = [executable] + arguments
      }
      let (exits, exited) = AsyncStream.makeStream(of: Int32.self, bufferingPolicy: .bufferingNewest(1))
      process.terminationHandler = { finished in
        exited.yield(finished.terminationStatus)
        exited.finish()
      }
      try process.run()
      for await status in exits { return status }
      throw CloudServeFailure.vanished(executable)
    }
  }
}

/// Why `harmony cloud serve` stopped.
enum CloudServeFailure: Error, CustomStringConvertible {
  case toolchain(String, Int32)
  case vanished(String)

  var description: String {
    switch self {
    case .toolchain(let version, let status): "swiftly could not install Swift \(version) (exit \(status))"
    case .vanished(let executable): "\(executable) ended without an exit status"
    }
  }
}
