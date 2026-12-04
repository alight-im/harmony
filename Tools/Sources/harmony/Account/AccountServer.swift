import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import KwiftDBQUIC

/// A server and the credentials to sign in to it, resolved from
/// ``AccountConnectionOptions``.
struct AccountServer: Sendable {
  var host: String
  var port: Int
  /// Answers the `hello` text, asked again before every session: an account
  /// token, a current Alight access token from `~/.alight`, or the app
  /// tunnel device's sign-in. Never printed.
  var signIn: @Sendable () async throws -> String
  var trustRoots: String?

  /// Signs in over sync with a temporary replica and runs `body` against the
  /// server, answering what it answers.
  ///
  /// - Parameter timeout: How long `body` may take before the command fails
  ///   as unreachable; nil for commands that run until they end themselves
  ///   (`follow`, `send`).
  func connect<Answer: Sendable>(
    timeout: Duration? = .seconds(30),
    _ body: @escaping @Sendable (HarmonyConnection) async throws -> Answer
  ) async throws -> Answer {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "harmony-cli-\(UUID().uuidString.lowercased())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        FileHandle.standardError.write(Data("could not remove \(directory.path): \(error)\n".utf8))
      }
    }
    let replica = try await Replica.harmony(in: directory)
    let trust: SyncTrust = trustRoots.map { .roots(path: $0) } ?? .systemRoots
    let transport = QUICSyncTransport(replica: replica, host: host, port: port, trust: trust)
    let connection = HarmonyConnection(
      replica: replica,
      tracking: try ConversationTracking(directory: directory),
      transport: transport,
      credentials: signIn
    )
    let host = host
    let answer = try await withThrowingTaskGroup(of: Answer.self) { group in
      group.addTask {
        await connection.run()
        throw CancellationError()
      }
      group.addTask { try await body(connection) }
      if let timeout {
        group.addTask {
          try await Task.sleep(for: timeout)
          throw AccountFailure.unreachable(host, await connection.currentState.endedReason)
        }
      }
      defer { group.cancelAll() }
      guard let answer = try await group.next() else { throw CancellationError() }
      return answer
    }
    try await connection.close()
    return answer
  }
}

extension ConnectionState {
  /// Why the last session ended, when the connection is waiting to retry.
  var endedReason: String? {
    if case .waiting(_, _, let reason) = self { reason } else { nil }
  }
}

extension LiveQuery {
  /// The query's result once the server has confirmed it.
  func synced() async throws -> Result {
    for try await snapshot in self where snapshot.isSynced {
      return snapshot.value
    }
    throw CancellationError()
  }
}
