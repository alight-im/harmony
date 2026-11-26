import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import KwiftDBQUIC

/// `harmony record`: starts and stops context export sessions on the server
/// (docs/DATA.md, Context export).
struct RecordCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "record",
    abstract: "Start and stop context export sessions.",
    discussion: """
      While recording, every model request one of the account's replies makes is written out as \
      Markdown on the server. Needs the context_export entitlement. The server is reached over sync, \
      like the apps: pass --host/--port/--token or set HARMONY_HOST, HARMONY_SYNC_PORT and \
      HARMONY_ACCOUNT_TOKEN.
      """,
    subcommands: [RecordStartCommand.self, RecordStopCommand.self]
  )
}

/// The server and sign-in every record subcommand connects with.
struct RecordConnectionOptions: ParsableArguments {
  @Option(help: "The server's host name (or HARMONY_HOST).")
  var host: String?

  @Option(help: "The server's sync UDP port (or HARMONY_SYNC_PORT, default 4433).")
  var port: Int?

  @Option(help: "The account token to sign in with (or HARMONY_ACCOUNT_TOKEN).")
  var token: String?

  @Option(help: "A PEM file of trusted roots for the server's certificate (or HARMONY_TLS_TRUST); the system roots without one.")
  var trustRoots: String?

  /// Resolves the options against the environment, failing on what is missing.
  func resolve() throws -> Resolved {
    let environment = ProcessInfo.processInfo.environment
    guard let host = host ?? environment["HARMONY_HOST"], !host.isEmpty else {
      throw ValidationError("pass --host or set HARMONY_HOST")
    }
    guard let token = token ?? environment["HARMONY_ACCOUNT_TOKEN"], !token.isEmpty else {
      throw ValidationError("pass --token or set HARMONY_ACCOUNT_TOKEN")
    }
    let portText = environment["HARMONY_SYNC_PORT"]
    let resolvedPort = port ?? portText.flatMap(Int.init) ?? 4433
    let roots = trustRoots ?? environment["HARMONY_TLS_TRUST"]
    return Resolved(host: host, port: resolvedPort, token: token, trustRoots: roots)
  }

  struct Resolved {
    var host: String
    var port: Int
    var token: String
    var trustRoots: String?
  }
}

extension RecordConnectionOptions.Resolved {
  /// Signs in over sync and runs `mutation` against the server, answering
  /// what it answers. Times out rather than hanging on an unreachable server.
  func mutate<Answer: Sendable>(
    _ mutation: @escaping @Sendable (HarmonyConnection) async throws -> Answer
  ) async throws -> Answer {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-record-\(UUID().uuidString.lowercased())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        FileHandle.standardError.write(Data("could not remove \(directory.path): \(error)\n".utf8))
      }
    }
    let replica = try await Replica.harmony(in: directory)
    let trust: SyncTrust = trustRoots.map { .roots(path: $0) } ?? .systemRoots
    let transport = QUICSyncTransport(replica: replica, host: host, port: port, trust: trust)
    let token = token
    let connection = HarmonyConnection(
      replica: replica,
      tracking: try ConversationTracking(directory: directory),
      transport: transport,
      credentials: { token }
    )
    return try await withThrowingTaskGroup(of: Answer.self) { group in
      group.addTask {
        await connection.run()
        throw CancellationError()
      }
      group.addTask { try await mutation(connection) }
      group.addTask {
        try await Task.sleep(for: .seconds(20))
        throw RecordFailure.unreachable(host)
      }
      defer { group.cancelAll() }
      guard let answer = try await group.next() else { throw CancellationError() }
      return answer
    }
  }
}

/// A `harmony record` failure.
enum RecordFailure: Error, LocalizedError {
  case unreachable(String)

  var errorDescription: String? {
    switch self {
    case .unreachable(let host): "the server at \(host) did not answer in time"
    }
  }
}

struct RecordStartCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "start", abstract: "Start recording model requests.")

  @OptionGroup var options: RecordConnectionOptions

  func run() async throws {
    let resolved = try options.resolve()
    let session = try await resolved.mutate { connection in
      try await connection.startRecording()
    }
    print("recording session \(session)")
  }
}

struct RecordStopCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "stop", abstract: "Stop recording model requests.")

  @OptionGroup var options: RecordConnectionOptions

  func run() async throws {
    let resolved = try options.resolve()
    try await resolved.mutate { connection in
      try await connection.stopRecording()
    }
    print("recording stopped")
  }
}
